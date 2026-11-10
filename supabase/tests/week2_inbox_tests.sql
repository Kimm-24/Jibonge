begin;

-- Setup check: fail clearly if a test account is missing
do $$
declare u text;
begin
  foreach u in array array['owen_mwah', 'amara15', 'kimaniii'] loop
    if not exists (select 1 from public.profiles where username = u) then
      raise exception 'SETUP FAIL: test account % not found', u;
    end if;
  end loop;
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
select set_config('t.owen',  (select id::text from public.profiles where username = 'owen_mwah'), true);
select set_config('t.amara', (select id::text from public.profiles where username = 'amara15'),  true);
select set_config('t.kim',   (select id::text from public.profiles where username = 'kimaniii'),  true);

select pg_temp.act_as(current_setting('t.owen')::uuid);
select set_config('t.conv_oa', public.get_or_create_conversation(current_setting('t.amara')::uuid)::text, true);
select set_config('t.conv_ok', public.get_or_create_conversation(current_setting('t.kim')::uuid)::text, true);
reset role;

select pg_temp.act_as(current_setting('t.amara')::uuid);
select set_config('t.conv_ak', public.get_or_create_conversation(current_setting('t.kim')::uuid)::text, true);
reset role;

-- These conversations may hold real messages. Empty them inside this
-- transaction so every count is exact. ROLLBACK restores everything.
delete from public.messages
 where conversation_id in (current_setting('t.conv_oa')::uuid,
                           current_setting('t.conv_ok')::uuid,
                           current_setting('t.conv_ak')::uuid);

update public.conversations
   set last_message_at = null, last_message_preview = null
 where id in (current_setting('t.conv_oa')::uuid,
              current_setting('t.conv_ok')::uuid,
              current_setting('t.conv_ak')::uuid);

-- Chronological inserts (the preview trigger ignores older messages)
insert into public.messages (id, conversation_id, sender_id, body, created_at) values
  (gen_random_uuid(), current_setting('t.conv_oa')::uuid, current_setting('t.owen')::uuid,  'o1', now() - interval '3 min'),
  (gen_random_uuid(), current_setting('t.conv_oa')::uuid, current_setting('t.owen')::uuid,  'o2', now() - interval '2 min'),
  (gen_random_uuid(), current_setting('t.conv_oa')::uuid, current_setting('t.amara')::uuid, 'a1', now() - interval '1 min'),
  (gen_random_uuid(), current_setting('t.conv_ak')::uuid, current_setting('t.kim')::uuid,   'k1', now());

-- I1: owen sees only owen<->amara (owen<->kim is empty, so hidden); unread 1; preview a1
do $$
declare n int; r record;
begin
  perform pg_temp.act_as(current_setting('t.owen')::uuid);
  select count(*) into n from public.get_inbox();
  select * into r from public.get_inbox() limit 1;
  reset role;
  if n <> 1 then raise exception 'I1 FAIL: expected 1 row, got %', n; end if;
  if r.other_username <> 'amara15' then raise exception 'I1 FAIL: wrong other user %', r.other_username; end if;
  if r.unread_count <> 1 then raise exception 'I1 FAIL: expected unread 1, got %', r.unread_count; end if;
  if r.last_message_preview <> 'a1' then raise exception 'I1 FAIL: wrong preview %', r.last_message_preview; end if;
  raise notice 'I1 PASS';
end $$;

-- I2: amara sees 2 rows in the order get_inbox returns them (kim, then owen); unread 1 and 2
do $$
declare names text[]; counts int[];
begin
  perform pg_temp.act_as(current_setting('t.amara')::uuid);
  select array_agg(u order by rn), array_agg(c order by rn) into names, counts
    from (select other_username u, unread_count c, ordinality rn
            from public.get_inbox() with ordinality) s;
  reset role;
  if names is distinct from array['kimaniii','owen_mwah'] then raise exception 'I2 FAIL: order %', names; end if;
  if counts is distinct from array[1,2] then raise exception 'I2 FAIL: unread counts %', counts; end if;
  raise notice 'I2 PASS';
end $$;

-- I3: after amara marks owen's chat read, that row is 0 and kim's row is still 1
do $$
declare names text[]; counts int[];
begin
  perform pg_temp.act_as(current_setting('t.amara')::uuid);
  perform public.mark_conversation_read(current_setting('t.conv_oa')::uuid);
  select array_agg(u order by rn), array_agg(c order by rn) into names, counts
    from (select other_username u, unread_count c, ordinality rn
            from public.get_inbox() with ordinality) s;
  reset role;
  if names is distinct from array['kimaniii','owen_mwah'] then raise exception 'I3 FAIL: order %', names; end if;
  if counts is distinct from array[1,0] then raise exception 'I3 FAIL: unread counts % for %', counts, names; end if;
  raise notice 'I3 PASS';
end $$;

-- I4: kim sees only amara (not owen<->amara, not the hidden owen<->kim); unread 0 (kim sent k1)
do $$
declare n int; r record;
begin
  perform pg_temp.act_as(current_setting('t.kim')::uuid);
  select count(*) into n from public.get_inbox();
  select * into r from public.get_inbox() limit 1;
  reset role;
  if n <> 1 then raise exception 'I4 FAIL: expected 1 row, got %', n; end if;
  if r.other_username <> 'amara15' or r.unread_count <> 0 then
    raise exception 'I4 FAIL: got % with unread %', r.other_username, r.unread_count;
  end if;
  raise notice 'I4 PASS';
end $$;

-- I5: once a first message exists in owen<->kim, it appears for both, newest first
insert into public.messages (id, conversation_id, sender_id, body, created_at)
values (gen_random_uuid(), current_setting('t.conv_ok')::uuid, current_setting('t.owen')::uuid, 'ok1', now() + interval '1 min');

do $$
declare o_names text[]; k_first text; k_unread int;
begin
  perform pg_temp.act_as(current_setting('t.owen')::uuid);
  select array_agg(u order by rn) into o_names
    from (select other_username u, ordinality rn
            from public.get_inbox() with ordinality) s;
  reset role;
  perform pg_temp.act_as(current_setting('t.kim')::uuid);
  select other_username, unread_count into k_first, k_unread
    from public.get_inbox() with ordinality
   order by ordinality
   limit 1;
  reset role;
  if o_names is distinct from array['kimaniii','amara15'] then raise exception 'I5 FAIL: owen order %', o_names; end if;
  if k_first <> 'owen_mwah' or k_unread <> 1 then raise exception 'I5 FAIL: kim sees % unread %', k_first, k_unread; end if;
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
