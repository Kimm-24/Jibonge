begin;

-- SETUP: both test accounts must exist, or later tests could pass without testing anything
do $$
begin
  if not exists (select 1 from public.profiles where username = 'owen_mwah') then
    raise exception 'SETUP FAILED: owen_mwah not found';
  end if;
  if not exists (select 1 from public.profiles where username = 'amara15') then
    raise exception 'SETUP FAILED: amara15 not found';
  end if;
end $$;

-- TEST 1: a user can edit their own display_name, bio and avatar_color
do $$
declare owen uuid; n int; r record;
begin
  select id into owen from public.profiles where username = 'owen_mwah';
  perform set_config('request.jwt.claims',
    json_build_object('sub', owen, 'role', 'authenticated')::text, true);
  set local role authenticated;
  update public.profiles
     set display_name = 'Owen Test', bio = 'Hello there', avatar_color = 'mint'
   where id = owen;
  get diagnostics n = row_count;
  reset role;

  if n <> 1 then raise exception 'TEST 1 FAILED: expected 1 row updated, got %', n; end if;
  select display_name, bio, avatar_color into r from public.profiles where id = owen;
  if r.display_name <> 'Owen Test' or r.bio <> 'Hello there' or r.avatar_color <> 'mint' then
    raise exception 'TEST 1 FAILED: values were not saved';
  end if;
end $$;

-- TESTS 2-4: username, id and created_at cannot be changed
do $$
declare owen uuid; col text; caught boolean;
begin
  select id into owen from public.profiles where username = 'owen_mwah';
  perform set_config('request.jwt.claims',
    json_build_object('sub', owen, 'role', 'authenticated')::text, true);
  set local role authenticated;

  foreach col in array array['username', 'id', 'created_at'] loop
    caught := false;
    begin
      if col = 'username' then
        update public.profiles set username = 'hacked_name' where id = owen;
      elsif col = 'id' then
        update public.profiles set id = gen_random_uuid() where id = owen;
      else
        update public.profiles set created_at = now() where id = owen;
      end if;
    exception when insufficient_privilege then caught := true;
    end;
    if not caught then raise exception 'TEST 2-4 FAILED: % was changeable', col; end if;
  end loop;
  reset role;
end $$;

-- TEST 5: a user cannot edit someone else's profile (RLS: 0 rows affected, bio unchanged)
do $$
declare owen uuid; amara uuid; n int; bio_before text; bio_after text;
begin
  select id into owen  from public.profiles where username = 'owen_mwah';
  select id into amara from public.profiles where username = 'amara15';
  select bio into bio_before from public.profiles where id = amara;

  perform set_config('request.jwt.claims',
    json_build_object('sub', owen, 'role', 'authenticated')::text, true);
  set local role authenticated;
  update public.profiles set bio = 'defaced' where id = amara;
  get diagnostics n = row_count;
  reset role;

  if n <> 0 then raise exception 'TEST 5 FAILED: edited another profile (% rows)', n; end if;
  select bio into bio_after from public.profiles where id = amara;
  if bio_after is distinct from bio_before then
    raise exception 'TEST 5 FAILED: the other profile changed';
  end if;
end $$;

-- TEST 6: a signed-out caller (anon) cannot update any profile
do $$
declare owen uuid; caught boolean := false;
begin
  select id into owen from public.profiles where username = 'owen_mwah';
  perform set_config('request.jwt.claims', '', true);
  set local role anon;
  begin
    update public.profiles set bio = 'anon edit' where id = owen;
  exception when insufficient_privilege then caught := true;
  end;
  reset role;
  if not caught then raise exception 'TEST 6 FAILED: anon could update'; end if;
end $$;

-- TESTS 7-11: each constraint rejects bad data
do $$
declare owen uuid; c text[]; caught boolean;
begin
  select id into owen from public.profiles where username = 'owen_mwah';
  perform set_config('request.jwt.claims',
    json_build_object('sub', owen, 'role', 'authenticated')::text, true);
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
      execute format('update public.profiles set %I = %L where id = %L', c[1], c[2], owen);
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
declare owen uuid; n int; caught boolean := false;
begin
  select id into owen from public.profiles where username = 'owen_mwah';
  perform set_config('request.jwt.claims',
    json_build_object('sub', owen, 'role', 'authenticated')::text, true);
  set local role authenticated;

  update public.profiles
     set display_name = repeat('a', 40), bio = repeat('b', 160), avatar_color = 'lavender'
   where id = owen;
  get diagnostics n = row_count;
  if n <> 1 then raise exception 'TEST 12 FAILED: boundary values rejected'; end if;

  begin
    update public.profiles set avatar_color = null where id = owen;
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
declare owen uuid; caught boolean := false;
begin
  select id into owen from public.profiles where username = 'owen_mwah';
  perform set_config('request.jwt.claims', '', true);
  set local role anon;
  begin
    perform public.get_or_create_conversation(owen);
  exception when sqlstate '28000' or sqlstate '42501' then caught := true;
  end;
  reset role;
  if not caught then raise exception 'TEST 14 FAILED: signed-out call was not rejected'; end if;
end $$;

-- TEST 15: self-chat is rejected (22023)
do $$
declare owen uuid; caught boolean := false;
begin
  select id into owen from public.profiles where username = 'owen_mwah';
  perform set_config('request.jwt.claims',
    json_build_object('sub', owen, 'role', 'authenticated')::text, true);
  set local role authenticated;
  begin
    perform public.get_or_create_conversation(owen);
  exception when sqlstate '22023' then caught := true;
  end;
  reset role;
  if not caught then raise exception 'TEST 15 FAILED: self-chat was allowed'; end if;
end $$;

-- TEST 16: both people get the same conversation id
do $$
declare owen uuid; amara uuid; id_from_owen uuid; id_from_amara uuid;
begin
  select id into owen  from public.profiles where username = 'owen_mwah';
  select id into amara from public.profiles where username = 'amara15';

  perform set_config('request.jwt.claims',
    json_build_object('sub', owen, 'role', 'authenticated')::text, true);
  set local role authenticated;
  id_from_owen := public.get_or_create_conversation(amara);
  reset role;

  perform set_config('request.jwt.claims',
    json_build_object('sub', amara, 'role', 'authenticated')::text, true);
  set local role authenticated;
  id_from_amara := public.get_or_create_conversation(owen);
  reset role;

  if id_from_owen is null or id_from_owen <> id_from_amara then
    raise exception 'TEST 16 FAILED: ids differ (% vs %)', id_from_owen, id_from_amara;
  end if;
end $$;

-- Undo everything, then print the result as the last statement so the editor shows it
rollback;

select 'ALL 16 TESTS PASSED' as result;
