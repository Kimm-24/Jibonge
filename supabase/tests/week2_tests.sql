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

-- Helper: act as a given user (or as signed-in-but-no-identity if null)
create or replace function pg_temp.act_as(p_uid uuid)
returns void language plpgsql as $$
begin
  perform set_config('request.jwt.claims',
    case when p_uid is null then '{}'
         else json_build_object('sub', p_uid, 'role', 'authenticated')::text end, true);
  perform set_config('request.jwt.claim.sub', coalesce(p_uid::text, ''), true);
  execute 'set local role authenticated';
end $$;

-- Setup (as postgres): look up users, create a conversation, seed messages
select set_config('t.a', (select id::text from public.profiles where username = 'msg_test_a'), true);
select set_config('t.b', (select id::text from public.profiles where username = 'msg_test_b'), true);
select set_config('t.c', (select id::text from public.profiles where username = 'msg_test_c'), true);

select pg_temp.act_as(current_setting('t.a')::uuid);
select set_config('t.conv',
  public.get_or_create_conversation(current_setting('t.b')::uuid)::text, true);
reset role;

-- The conversation may already hold real messages. Mark them read inside this
-- test transaction so the counts below are exact. ROLLBACK restores them.
update public.messages
   set read_at = now()
 where conversation_id = current_setting('t.conv')::uuid
   and read_at is null;

insert into public.messages (id, conversation_id, sender_id, body, created_at) values
  (gen_random_uuid(), current_setting('t.conv')::uuid, current_setting('t.a')::uuid, 'o1', now() - interval '3 min'),
  (gen_random_uuid(), current_setting('t.conv')::uuid, current_setting('t.a')::uuid, 'o2', now() - interval '2 min'),
  (gen_random_uuid(), current_setting('t.conv')::uuid, current_setting('t.a')::uuid, 'o3', now() - interval '1 min'),
  (gen_random_uuid(), current_setting('t.conv')::uuid, current_setting('t.b')::uuid, 'a1', now());

select set_config('t.fingerprint',
  (select md5(string_agg(id::text || body || created_at::text, '|' order by id))
     from public.messages where conversation_id = current_setting('t.conv')::uuid), true);

-- T1: sender calls it: marks only the OTHER person's message (1), never their own
do $$
declare n int; own_unread int;
begin
  perform pg_temp.act_as(current_setting('t.a')::uuid);
  n := public.mark_conversation_read(current_setting('t.conv')::uuid);
  reset role;
  select count(*) into own_unread from public.messages
   where conversation_id = current_setting('t.conv')::uuid
     and sender_id = current_setting('t.a')::uuid and read_at is null;
  if n <> 1 then raise exception 'T1 FAIL: expected 1, got %', n; end if;
  if own_unread <> 3 then raise exception 'T1 FAIL: sender own messages were changed (% unread)', own_unread; end if;
  raise notice 'T1 PASS';
end $$;

-- T2: recipient marks N unread, gets N back, and the rows really are marked
do $$
declare n int; still_unread int;
begin
  perform pg_temp.act_as(current_setting('t.b')::uuid);
  n := public.mark_conversation_read(current_setting('t.conv')::uuid);
  reset role;
  select count(*) into still_unread from public.messages
   where conversation_id = current_setting('t.conv')::uuid
     and sender_id = current_setting('t.a')::uuid and read_at is null;
  if n <> 3 then raise exception 'T2 FAIL: expected 3, got %', n; end if;
  if still_unread <> 0 then raise exception 'T2 FAIL: % of account A messages still unread', still_unread; end if;
  raise notice 'T2 PASS';
end $$;

-- T3: calling again returns 0 (also covers "no unread messages")
do $$
declare n int;
begin
  perform pg_temp.act_as(current_setting('t.b')::uuid);
  n := public.mark_conversation_read(current_setting('t.conv')::uuid);
  reset role;
  if n <> 0 then raise exception 'T3 FAIL: expected 0, got %', n; end if;
  raise notice 'T3 PASS';
end $$;

-- T4: an existing read_at is never overwritten.
-- now() is constant inside one transaction, so force a distinctive old value first.
do $$
declare
  old_ts timestamptz := timestamptz '2020-01-01 12:00:00+00';
  after_ts timestamptz;
  n int;
begin
  update public.messages set read_at = old_ts
   where conversation_id = current_setting('t.conv')::uuid and body = 'o1';
  perform pg_temp.act_as(current_setting('t.b')::uuid);
  n := public.mark_conversation_read(current_setting('t.conv')::uuid);
  reset role;
  select read_at into after_ts from public.messages
   where conversation_id = current_setting('t.conv')::uuid and body = 'o1';
  if n <> 0 then raise exception 'T4 FAIL: expected 0, got %', n; end if;
  if after_ts is distinct from old_ts then raise exception 'T4 FAIL: read_at was overwritten (%)', after_ts; end if;
  raise notice 'T4 PASS';
end $$;

-- T5: a non-participant gets an error
do $$
begin
  perform pg_temp.act_as(current_setting('t.c')::uuid);
  begin
    perform public.mark_conversation_read(current_setting('t.conv')::uuid);
    reset role;
    raise exception 'T5 FAIL: no error for non-participant';
  exception when sqlstate 'P0002' then
    reset role;
    raise notice 'T5 PASS';
  end;
end $$;

-- T6: an unknown conversation id gives the same error
do $$
begin
  perform pg_temp.act_as(current_setting('t.a')::uuid);
  begin
    perform public.mark_conversation_read(gen_random_uuid());
    reset role;
    raise exception 'T6 FAIL: no error for unknown id';
  exception when sqlstate 'P0002' then
    reset role;
    raise notice 'T6 PASS';
  end;
end $$;

-- T7: authenticated role but no identity: "Not signed in"
do $$
begin
  perform pg_temp.act_as(null);
  begin
    perform public.mark_conversation_read(current_setting('t.conv')::uuid);
    reset role;
    raise exception 'T7 FAIL: no error when signed out';
  exception when sqlstate '28000' then
    reset role;
    raise notice 'T7 PASS';
  end;
end $$;

-- T8: anon cannot execute the function at all
do $$
begin
  set local role anon;
  begin
    perform public.mark_conversation_read(current_setting('t.conv')::uuid);
    reset role;
    raise exception 'T8 FAIL: anon could execute';
  exception when sqlstate '42501' then
    reset role;
    raise notice 'T8 PASS';
  end;
end $$;

-- T9: message ids, bodies and created_at are untouched by all of the above
do $$
declare fp text;
begin
  select md5(string_agg(id::text || body || created_at::text, '|' order by id)) into fp
    from public.messages where conversation_id = current_setting('t.conv')::uuid;
  if fp is distinct from current_setting('t.fingerprint') then raise exception 'T9 FAIL: message data changed'; end if;
  raise notice 'T9 PASS';
end $$;

rollback;

-- Only reached if every test above passed
select 'ALL 9 TESTS PASSED' as result;
