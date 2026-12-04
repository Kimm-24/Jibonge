begin;

-- Refuse to use missing, overlapping, or already-used test accounts.
do $$
declare
  v_a uuid;
  v_b uuid;
  v_c uuid;
  v_count integer;
begin
  if current_user <> 'postgres' then
    raise exception 'SETUP FAIL: run this script in the Supabase SQL Editor as postgres. The transaction is aborted; run ROLLBACK before rerunning.';
  end if;

  select count(*) into v_count from public.profiles where username = 'msg_test_a';
  if v_count <> 1 then
    raise exception 'SETUP FAIL: expected exactly one profile named msg_test_a.';
  end if;
  select id into v_a from public.profiles where username = 'msg_test_a';

  select count(*) into v_count from public.profiles where username = 'msg_test_b';
  if v_count <> 1 then
    raise exception 'SETUP FAIL: expected exactly one profile named msg_test_b.';
  end if;
  select id into v_b from public.profiles where username = 'msg_test_b';

  select count(*) into v_count from public.profiles where username = 'msg_test_c';
  if v_count <> 1 then
    raise exception 'SETUP FAIL: expected exactly one profile named msg_test_c.';
  end if;
  select id into v_c from public.profiles where username = 'msg_test_c';

  if v_a = v_b or v_a = v_c or v_b = v_c then
    raise exception 'SETUP FAIL: messaging test accounts must be distinct.';
  end if;

  if exists (
    select 1
      from public.conversations
     where user_a in (v_a, v_b, v_c)
        or user_b in (v_a, v_b, v_c)
  ) then
    raise exception 'SETUP FAIL: messaging test accounts must not have existing conversations.';
  end if;
end $$;

create or replace function pg_temp.act_as(p_uid uuid)
returns void language plpgsql as $$
begin
  perform set_config('request.jwt.claims',
    case when p_uid is null then '{}'
         else json_build_object('sub', p_uid, 'role', 'authenticated')::text end, true);
  perform set_config('request.jwt.claim.sub', coalesce(p_uid::text, ''), true);
  execute 'set local role authenticated';
end $$;

-- Setup (as postgres)
select set_config('t.a', (select id::text from public.profiles where username = 'msg_test_a'), true);
select set_config('t.b', (select id::text from public.profiles where username = 'msg_test_b'), true);
select set_config('t.c', (select id::text from public.profiles where username = 'msg_test_c'), true);

select pg_temp.act_as(current_setting('t.a')::uuid);
select set_config('t.conv_ab', public.get_or_create_conversation(current_setting('t.b')::uuid)::text, true);
select set_config('t.conv_ac', public.get_or_create_conversation(current_setting('t.c')::uuid)::text, true);
reset role;

select pg_temp.act_as(current_setting('t.b')::uuid);
select set_config('t.conv_bc', public.get_or_create_conversation(current_setting('t.c')::uuid)::text, true);
reset role;

-- These conversations may hold real messages. Empty them inside this
-- transaction so every count is exact. ROLLBACK restores everything.
delete from public.messages
 where conversation_id in (current_setting('t.conv_ab')::uuid,
                           current_setting('t.conv_ac')::uuid,
                           current_setting('t.conv_bc')::uuid);

update public.conversations
   set last_message_at = null, last_message_preview = null
 where id in (current_setting('t.conv_ab')::uuid,
              current_setting('t.conv_ac')::uuid,
              current_setting('t.conv_bc')::uuid);

-- Chronological inserts (the preview trigger ignores older messages)
insert into public.messages (id, conversation_id, sender_id, body, created_at) values
  (gen_random_uuid(), current_setting('t.conv_ab')::uuid, current_setting('t.a')::uuid, 'o1', now() - interval '3 min'),
  (gen_random_uuid(), current_setting('t.conv_ab')::uuid, current_setting('t.a')::uuid, 'o2', now() - interval '2 min'),
  (gen_random_uuid(), current_setting('t.conv_ab')::uuid, current_setting('t.b')::uuid, 'a1', now() - interval '1 min'),
  (gen_random_uuid(), current_setting('t.conv_bc')::uuid, current_setting('t.c')::uuid, 'k1', now());

-- I1: account A sees only A<->B (A<->C is empty, so hidden); unread 1; preview a1
do $$
declare n int; r record;
begin
  perform pg_temp.act_as(current_setting('t.a')::uuid);
  select count(*) into n from public.get_inbox();
  select * into r from public.get_inbox() limit 1;
  reset role;
  if n <> 1 then raise exception 'I1 FAIL: expected 1 row, got %', n; end if;
  if r.other_username <> 'msg_test_b' then raise exception 'I1 FAIL: wrong other user %', r.other_username; end if;
  if r.unread_count <> 1 then raise exception 'I1 FAIL: expected unread 1, got %', r.unread_count; end if;
  if r.last_message_preview <> 'a1' then raise exception 'I1 FAIL: wrong preview %', r.last_message_preview; end if;
  raise notice 'I1 PASS';
end $$;

-- I2: account B sees 2 rows in the order get_inbox returns them (C, then A); unread 1 and 2
do $$
declare names text[]; counts int[];
begin
  perform pg_temp.act_as(current_setting('t.b')::uuid);
  select array_agg(u order by rn), array_agg(c order by rn) into names, counts
    from (select other_username u, unread_count c, ordinality rn
            from public.get_inbox() with ordinality) s;
  reset role;
  if names is distinct from array['msg_test_c','msg_test_a'] then raise exception 'I2 FAIL: order %', names; end if;
  if counts is distinct from array[1,2] then raise exception 'I2 FAIL: unread counts %', counts; end if;
  raise notice 'I2 PASS';
end $$;

-- I3: after account B marks A's chat read, that row is 0 and C's row is still 1
do $$
declare names text[]; counts int[];
begin
  perform pg_temp.act_as(current_setting('t.b')::uuid);
  perform public.mark_conversation_read(current_setting('t.conv_ab')::uuid);
  select array_agg(u order by rn), array_agg(c order by rn) into names, counts
    from (select other_username u, unread_count c, ordinality rn
            from public.get_inbox() with ordinality) s;
  reset role;
  if names is distinct from array['msg_test_c','msg_test_a'] then raise exception 'I3 FAIL: order %', names; end if;
  if counts is distinct from array[1,0] then raise exception 'I3 FAIL: unread counts % for %', counts, names; end if;
  raise notice 'I3 PASS';
end $$;

-- I4: account C sees only B (not A<->B, not the hidden A<->C); unread 0 (C sent k1)
do $$
declare n int; r record;
begin
  perform pg_temp.act_as(current_setting('t.c')::uuid);
  select count(*) into n from public.get_inbox();
  select * into r from public.get_inbox() limit 1;
  reset role;
  if n <> 1 then raise exception 'I4 FAIL: expected 1 row, got %', n; end if;
  if r.other_username <> 'msg_test_b' or r.unread_count <> 0 then
    raise exception 'I4 FAIL: got % with unread %', r.other_username, r.unread_count;
  end if;
  raise notice 'I4 PASS';
end $$;

-- I5: once a first message exists in A<->C, it appears for both, newest first
insert into public.messages (id, conversation_id, sender_id, body, created_at)
values (gen_random_uuid(), current_setting('t.conv_ac')::uuid, current_setting('t.a')::uuid, 'ok1', now() + interval '1 min');

do $$
declare o_names text[]; k_first text; k_unread int;
begin
  perform pg_temp.act_as(current_setting('t.a')::uuid);
  select array_agg(u order by rn) into o_names
    from (select other_username u, ordinality rn
            from public.get_inbox() with ordinality) s;
  reset role;
  perform pg_temp.act_as(current_setting('t.c')::uuid);
  select other_username, unread_count into k_first, k_unread
    from public.get_inbox() with ordinality
   order by ordinality
   limit 1;
  reset role;
  if o_names is distinct from array['msg_test_c','msg_test_b'] then raise exception 'I5 FAIL: account A order %', o_names; end if;
  if k_first <> 'msg_test_a' or k_unread <> 1 then raise exception 'I5 FAIL: account C sees % unread %', k_first, k_unread; end if;
  raise notice 'I5 PASS';
end $$;

-- I6: authenticated role with no identity gets zero rows
do $$
declare n int;
begin
  perform pg_temp.act_as(null);
  select count(*) into n from public.get_inbox();
  reset role;
  if n <> 0 then raise exception 'I6 FAIL: expected 0 rows, got %', n; end if;
  raise notice 'I6 PASS';
end $$;

-- I7: anon cannot execute get_inbox
do $$
begin
  set local role anon;
  begin
    perform * from public.get_inbox();
    reset role;
    raise exception 'I7 FAIL: anon could execute';
  exception when sqlstate '42501' then
    reset role;
    raise notice 'I7 PASS';
  end;
end $$;

rollback;

-- Only reached if every test above passed
select 'ALL 7 INBOX TESTS PASSED' as result;
