begin;

-- Refuse to use missing, overlapping, or already-used test accounts.
do $$
declare
  v_a uuid;
  v_b uuid;
  v_count integer;
begin
  if current_user <> 'postgres' then
    raise exception 'SETUP FAIL: run this script in the Supabase SQL Editor as postgres. The transaction is aborted; run ROLLBACK; before rerunning.';
  end if;

  select count(*) into v_count from public.profiles where username = 'msg_test_a';
  if v_count <> 1 then
    raise exception 'SETUP FAIL: expected exactly one profile named msg_test_a. The transaction is aborted; run ROLLBACK; before correcting fixtures and rerunning.';
  end if;
  select id into v_a from public.profiles where username = 'msg_test_a';

  select count(*) into v_count from public.profiles where username = 'msg_test_b';
  if v_count <> 1 then
    raise exception 'SETUP FAIL: expected exactly one profile named msg_test_b. The transaction is aborted; run ROLLBACK; before correcting fixtures and rerunning.';
  end if;
  select id into v_b from public.profiles where username = 'msg_test_b';

  if v_a = v_b then
    raise exception 'SETUP FAIL: messaging test accounts must be distinct. The transaction is aborted; run ROLLBACK; before correcting fixtures and rerunning.';
  end if;

  if exists (
    select 1
      from public.conversations
     where user_a in (v_a, v_b)
        or user_b in (v_a, v_b)
  ) then
    raise exception 'SETUP FAIL: messaging test accounts must not have existing conversations. The transaction is aborted; run ROLLBACK; before correcting fixtures and rerunning.';
  end if;
end $$;

-- TEST 1: a user can edit their own display_name, bio and avatar_color
do $$
declare a uuid; n int; r record;
begin
  select id into a from public.profiles where username = 'msg_test_a';
  perform set_config('request.jwt.claims',
    json_build_object('sub', a, 'role', 'authenticated')::text, true);
  set local role authenticated;
  update public.profiles
     set display_name = 'Test A', bio = 'Hello there', avatar_color = 'mint'
   where id = a;
  get diagnostics n = row_count;
  reset role;

  if n <> 1 then raise exception 'TEST 1 FAILED: expected 1 row updated, got %', n; end if;
  select display_name, bio, avatar_color into r from public.profiles where id = a;
  if r.display_name <> 'Test A' or r.bio <> 'Hello there' or r.avatar_color <> 'mint' then
    raise exception 'TEST 1 FAILED: values were not saved';
  end if;
end $$;

-- TESTS 2-4: username, id and created_at cannot be changed
do $$
declare a uuid; col text; caught boolean;
begin
  select id into a from public.profiles where username = 'msg_test_a';
  perform set_config('request.jwt.claims',
    json_build_object('sub', a, 'role', 'authenticated')::text, true);
  set local role authenticated;

  foreach col in array array['username', 'id', 'created_at'] loop
    caught := false;
    begin
      if col = 'username' then
        update public.profiles set username = 'hacked_name' where id = a;
      elsif col = 'id' then
        update public.profiles set id = gen_random_uuid() where id = a;
      else
        update public.profiles set created_at = now() where id = a;
      end if;
    exception when insufficient_privilege then caught := true;
    end;
    if not caught then raise exception 'TEST 2-4 FAILED: % was changeable', col; end if;
  end loop;
  reset role;
end $$;

-- TEST 5: a user cannot edit someone else's profile (RLS: 0 rows affected, bio unchanged)
do $$
declare a uuid; b uuid; n int; bio_before text; bio_after text;
begin
  select id into a from public.profiles where username = 'msg_test_a';
  select id into b from public.profiles where username = 'msg_test_b';
  select bio into bio_before from public.profiles where id = b;

  perform set_config('request.jwt.claims',
    json_build_object('sub', a, 'role', 'authenticated')::text, true);
  set local role authenticated;
  update public.profiles set bio = 'defaced' where id = b;
  get diagnostics n = row_count;
  reset role;

  if n <> 0 then raise exception 'TEST 5 FAILED: edited another profile (% rows)', n; end if;
  select bio into bio_after from public.profiles where id = b;
  if bio_after is distinct from bio_before then
    raise exception 'TEST 5 FAILED: the other profile changed';
  end if;
end $$;

-- TEST 6: a signed-out caller (anon) cannot update any profile
do $$
declare a uuid; caught boolean := false;
begin
  select id into a from public.profiles where username = 'msg_test_a';
  perform set_config('request.jwt.claims', '', true);
  set local role anon;
  begin
    update public.profiles set bio = 'anon edit' where id = a;
  exception when insufficient_privilege then caught := true;
  end;
  reset role;
  if not caught then raise exception 'TEST 6 FAILED: anon could update'; end if;
end $$;

-- TESTS 7-11: each constraint rejects bad data
do $$
declare a uuid; c text[]; caught boolean;
begin
  select id into a from public.profiles where username = 'msg_test_a';
  perform set_config('request.jwt.claims',
    json_build_object('sub', a, 'role', 'authenticated')::text, true);
  set local role authenticated;

  foreach c slice 1 in array array[
    array['display_name', ''],
    array['display_name', '   '],
    array['display_name', repeat('a', 41)],
    array['bio',          repeat('b', 161)],
    array['avatar_color', 'pink']
  ] loop
    caught := false;
    begin
      execute format('update public.profiles set %I = %L where id = %L', c[1], c[2], a);
    exception when check_violation then caught := true;
    end;
    if not caught then
      raise exception 'TEST 7-11 FAILED: % accepted a bad value', c[1];
    end if;
  end loop;
  reset role;
end $$;

-- TEST 12: the limits are accepted (40-char name, 160-char bio, valid colour); NULL colour is rejected (column is NOT NULL)
do $$
declare a uuid; n int; caught boolean := false;
begin
  select id into a from public.profiles where username = 'msg_test_a';
  perform set_config('request.jwt.claims',
    json_build_object('sub', a, 'role', 'authenticated')::text, true);
  set local role authenticated;

  update public.profiles
     set display_name = repeat('a', 40), bio = repeat('b', 160), avatar_color = 'lavender'
   where id = a;
  get diagnostics n = row_count;
  if n <> 1 then raise exception 'TEST 12 FAILED: boundary values rejected'; end if;

  begin
    update public.profiles set avatar_color = null where id = a;
  exception when not_null_violation then caught := true;
  end;
  reset role;
  if not caught then raise exception 'TEST 12 FAILED: NULL avatar_color was accepted'; end if;
end $$;

-- TEST 13: the trigger on auth.users calls an enabled SECURITY DEFINER public.handle_new_user
do $$
declare trigger_is_definer boolean;
begin
  select p.prosecdef into trigger_is_definer
    from pg_trigger t
    join pg_proc p on p.oid = t.tgfoid
   where t.tgrelid = 'auth.users'::regclass
     and p.pronamespace = 'public'::regnamespace
     and p.proname = 'handle_new_user'
     and not t.tgisinternal
     and t.tgenabled::text in ('O', 'A')
   limit 1;

  if trigger_is_definer is null then
    raise exception 'TEST 13 FAILED: no enabled trigger on auth.users calls public.handle_new_user';
  end if;

  if not trigger_is_definer then
    raise exception 'TEST 13 FAILED: public.handle_new_user is not SECURITY DEFINER';
  end if;
end $$;

-- TEST 14: a signed-out caller cannot get a conversation (28000 from the function, or 42501 if EXECUTE is revoked)
do $$
declare a uuid; caught boolean := false;
begin
  select id into a from public.profiles where username = 'msg_test_a';
  perform set_config('request.jwt.claims', '', true);
  set local role anon;
  begin
    perform public.get_or_create_conversation(a);
  exception when sqlstate '28000' or sqlstate '42501' then caught := true;
  end;
  reset role;
  if not caught then raise exception 'TEST 14 FAILED: signed-out call was not rejected'; end if;
end $$;

-- TEST 15: self-chat is rejected (22023)
do $$
declare a uuid; caught boolean := false;
begin
  select id into a from public.profiles where username = 'msg_test_a';
  perform set_config('request.jwt.claims',
    json_build_object('sub', a, 'role', 'authenticated')::text, true);
  set local role authenticated;
  begin
    perform public.get_or_create_conversation(a);
  exception when sqlstate '22023' then caught := true;
  end;
  reset role;
  if not caught then raise exception 'TEST 15 FAILED: self-chat was allowed'; end if;
end $$;

-- TEST 16: both people get the same conversation id
do $$
declare a uuid; b uuid; id_from_a uuid; id_from_b uuid;
begin
  select id into a from public.profiles where username = 'msg_test_a';
  select id into b from public.profiles where username = 'msg_test_b';

  perform set_config('request.jwt.claims',
    json_build_object('sub', a, 'role', 'authenticated')::text, true);
  set local role authenticated;
  id_from_a := public.get_or_create_conversation(b);
  reset role;

  perform set_config('request.jwt.claims',
    json_build_object('sub', b, 'role', 'authenticated')::text, true);
  set local role authenticated;
  id_from_b := public.get_or_create_conversation(a);
  reset role;

  if id_from_a is null or id_from_a <> id_from_b then
    raise exception 'TEST 16 FAILED: ids differ (% vs %)', id_from_a, id_from_b;
  end if;
end $$;

-- Undo everything, then print the result as the last statement so the editor shows it
rollback;

select 'ALL 16 TESTS PASSED' as result;
