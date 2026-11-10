-- day3_tests.sql
-- Jibonge Day 3: prove the backend rules before building on them.
-- Run in the Supabase SQL editor AFTER day2_schema_rls.sql succeeded. Safe to re-run.
--
-- A = owen.kimani, B = amara12, C = a stranger who is not in A and B's conversation.
-- The script impersonates each user (role + JWT claims), tries an action, and records
-- whether the result matches what we intended. The last statement shows the results.
--
-- WARNING: it deletes any conversation between A and B at the start and the end.
-- Run it before you have real messages between these two accounts.

drop table if exists pg_temp.test_results;
drop table if exists pg_temp.ctx;
create temp table test_results (n serial primary key, test text, expected text, actual text);
create temp table ctx (k text primary key, v text);

-- Runs one statement as a given user/role and returns 'ok', the SQLSTATE of the
-- error (42501 = permission denied / RLS, 23514 = check violation, 23505 = duplicate),
-- or the value of a select. {conv} in the statement is replaced with the test conversation id.
create or replace function pg_temp.try_as(p_uid uuid, p_role text, p_stmt text)
returns text
language plpgsql
as $$
declare
  res text;
  sql text := replace(p_stmt, '{conv}', coalesce(current_setting('jibonge.conv', true), ''));
begin
  perform set_config(
    'request.jwt.claims',
    case when p_uid is null then '' else json_build_object('sub', p_uid, 'role', p_role)::text end,
    true
  );
  if p_role <> 'postgres' then
    execute format('set local role %I', p_role);
  end if;
  begin
    if lower(left(ltrim(sql), 6)) = 'select' then
      execute sql into res;
      res := coalesce(res, 'null');
    else
      execute sql;
      res := 'ok';
    end if;
  exception when others then
    res := sqlstate;
  end;
  reset role;
  perform set_config('request.jwt.claims', '', true);
  return res;
end;
$$;

create or replace function pg_temp.t(p_test text, p_expected text, p_uid uuid, p_role text, p_stmt text)
returns void
language plpgsql
as $$
begin
  insert into test_results (test, expected, actual)
  values (p_test, p_expected, pg_temp.try_as(p_uid, p_role, p_stmt));
end;
$$;

-- Safety guard: refuse to run if these two accounts already have real messages,
-- because the cleanup below would delete them.
do $$
begin
  if exists (
    select 1
      from public.messages m
      join public.conversations c on c.id = m.conversation_id
     where c.user_a in ('8ee4a5c5-1a13-43c5-bb01-7ea8f432001d', '7a5863b0-c149-40c2-9275-341dc699ee01')
       and c.user_b in ('8ee4a5c5-1a13-43c5-bb01-7ea8f432001d', '7a5863b0-c149-40c2-9275-341dc699ee01')
  ) then
    raise exception 'Refusing to run: these accounts already have messages. If they are leftovers from an earlier failed test run, delete them first: delete from public.conversations where user_a in (''8ee4a5c5-1a13-43c5-bb01-7ea8f432001d'', ''7a5863b0-c149-40c2-9275-341dc699ee01'') and user_b in (''8ee4a5c5-1a13-43c5-bb01-7ea8f432001d'', ''7a5863b0-c149-40c2-9275-341dc699ee01'');';
  end if;
end;
$$;

-- Start clean
delete from public.conversations
 where user_a in ('8ee4a5c5-1a13-43c5-bb01-7ea8f432001d', '7a5863b0-c149-40c2-9275-341dc699ee01') and user_b in ('8ee4a5c5-1a13-43c5-bb01-7ea8f432001d', '7a5863b0-c149-40c2-9275-341dc699ee01');

-- ============================================================
-- 1. Create-or-get conversation
-- ============================================================
select pg_temp.t('Signed-out user cannot call create-or-get', '42501', null, 'anon',
  $q$select public.get_or_create_conversation('7a5863b0-c149-40c2-9275-341dc699ee01')::text$q$);

insert into ctx values ('conv',
  pg_temp.try_as('8ee4a5c5-1a13-43c5-bb01-7ea8f432001d', 'authenticated', $q$select public.get_or_create_conversation('7a5863b0-c149-40c2-9275-341dc699ee01')::text$q$));
insert into test_results (test, expected, actual)
select 'A creates a conversation with B', 'uuid',
       case when v ~ '^[0-9a-f-]{36}$' then 'uuid' else v end
  from ctx where k = 'conv';
select set_config('jibonge.conv', (select v from ctx where k = 'conv'), false);

insert into ctx values ('conv_b',
  pg_temp.try_as('7a5863b0-c149-40c2-9275-341dc699ee01', 'authenticated', $q$select public.get_or_create_conversation('8ee4a5c5-1a13-43c5-bb01-7ea8f432001d')::text$q$));
insert into test_results (test, expected, actual)
select 'B gets the same conversation from the other side', 'same id',
       case when (select v from ctx where k = 'conv_b') = (select v from ctx where k = 'conv')
            then 'same id' else 'different: ' || (select v from ctx where k = 'conv_b') end;

insert into ctx values ('conv_a2',
  pg_temp.try_as('8ee4a5c5-1a13-43c5-bb01-7ea8f432001d', 'authenticated', $q$select public.get_or_create_conversation('7a5863b0-c149-40c2-9275-341dc699ee01')::text$q$));
insert into test_results (test, expected, actual)
select 'A calling twice returns the same conversation', 'same id',
       case when (select v from ctx where k = 'conv_a2') = (select v from ctx where k = 'conv')
            then 'same id' else 'different' end;

select pg_temp.t('Only one conversation exists for the pair', '1', null, 'postgres',
  $q$select count(*)::text from public.conversations where user_a in ('8ee4a5c5-1a13-43c5-bb01-7ea8f432001d','7a5863b0-c149-40c2-9275-341dc699ee01') and user_b in ('8ee4a5c5-1a13-43c5-bb01-7ea8f432001d','7a5863b0-c149-40c2-9275-341dc699ee01')$q$);

select pg_temp.t('Cannot start a conversation with yourself', '22023', '8ee4a5c5-1a13-43c5-bb01-7ea8f432001d', 'authenticated',
  $q$select public.get_or_create_conversation('8ee4a5c5-1a13-43c5-bb01-7ea8f432001d')::text$q$);

select pg_temp.t('Cannot start a conversation with a user that does not exist', 'P0002', '8ee4a5c5-1a13-43c5-bb01-7ea8f432001d', 'authenticated',
  $q$select public.get_or_create_conversation('00000000-0000-4000-8000-000000000003')::text$q$);

-- ============================================================
-- 2. Direct table access
-- ============================================================
select pg_temp.t('A cannot insert a conversation directly', '42501', '8ee4a5c5-1a13-43c5-bb01-7ea8f432001d', 'authenticated',
  $q$insert into public.conversations (user_a, user_b) values (least('8ee4a5c5-1a13-43c5-bb01-7ea8f432001d'::uuid,'00000000-0000-4000-8000-000000000003'::uuid), greatest('8ee4a5c5-1a13-43c5-bb01-7ea8f432001d'::uuid,'00000000-0000-4000-8000-000000000003'::uuid))$q$);

select pg_temp.t('Signed-out user cannot read conversations', '42501', null, 'anon',
  $q$select count(*)::text from public.conversations$q$);

select pg_temp.t('Signed-out user cannot read messages', '42501', null, 'anon',
  $q$select count(*)::text from public.messages$q$);

-- ============================================================
-- 3. Sending and reading messages
-- ============================================================
select pg_temp.t('A sends a message as self', 'ok', '8ee4a5c5-1a13-43c5-bb01-7ea8f432001d', 'authenticated',
  $q$insert into public.messages (conversation_id, sender_id, body) values ('{conv}', '8ee4a5c5-1a13-43c5-bb01-7ea8f432001d', '  Hey!   Are you free later?  ')$q$);

select pg_temp.t('Preview is trimmed and whitespace-collapsed', 'Hey! Are you free later?', null, 'postgres',
  $q$select last_message_preview from public.conversations where id = '{conv}'$q$);

select pg_temp.t('B can see A''s message', '1', '7a5863b0-c149-40c2-9275-341dc699ee01', 'authenticated',
  $q$select count(*)::text from public.messages where conversation_id = '{conv}'$q$);

select pg_temp.t('B replies as self', 'ok', '7a5863b0-c149-40c2-9275-341dc699ee01', 'authenticated',
  $q$insert into public.messages (conversation_id, sender_id, body) values ('{conv}', '7a5863b0-c149-40c2-9275-341dc699ee01', 'Yeah, what''s up? 😊')$q$);

select pg_temp.t('Preview updates to the latest message', 'Yeah, what''s up? 😊', null, 'postgres',
  $q$select last_message_preview from public.conversations where id = '{conv}'$q$);

select pg_temp.t('A sees both messages', '2', '8ee4a5c5-1a13-43c5-bb01-7ea8f432001d', 'authenticated',
  $q$select count(*)::text from public.messages where conversation_id = '{conv}'$q$);

-- ============================================================
-- 4. Spoofing and strangers
-- ============================================================
select pg_temp.t('A cannot send as B (spoofed sender_id)', '42501', '8ee4a5c5-1a13-43c5-bb01-7ea8f432001d', 'authenticated',
  $q$insert into public.messages (conversation_id, sender_id, body) values ('{conv}', '7a5863b0-c149-40c2-9275-341dc699ee01', 'spoofed')$q$);

select pg_temp.t('Stranger sees 0 conversations', '0', '00000000-0000-4000-8000-000000000003', 'authenticated',
  $q$select count(*)::text from public.conversations$q$);

select pg_temp.t('Stranger sees 0 messages', '0', '00000000-0000-4000-8000-000000000003', 'authenticated',
  $q$select count(*)::text from public.messages$q$);

select pg_temp.t('Stranger cannot send into A and B''s conversation', '42501', '00000000-0000-4000-8000-000000000003', 'authenticated',
  $q$insert into public.messages (conversation_id, sender_id, body) values ('{conv}', '00000000-0000-4000-8000-000000000003', 'hello?')$q$);

-- ============================================================
-- 5. Locked-down columns and operations
-- ============================================================
select pg_temp.t('Cannot insert a message with read_at pre-set', '42501', '8ee4a5c5-1a13-43c5-bb01-7ea8f432001d', 'authenticated',
  $q$insert into public.messages (conversation_id, sender_id, body, read_at) values ('{conv}', '8ee4a5c5-1a13-43c5-bb01-7ea8f432001d', 'x', now())$q$);

select pg_temp.t('Cannot insert a message with a fake created_at', '42501', '8ee4a5c5-1a13-43c5-bb01-7ea8f432001d', 'authenticated',
  $q$insert into public.messages (conversation_id, sender_id, body, created_at) values ('{conv}', '8ee4a5c5-1a13-43c5-bb01-7ea8f432001d', 'x', now() - interval '1 day')$q$);

select pg_temp.t('Cannot edit a message', '42501', '8ee4a5c5-1a13-43c5-bb01-7ea8f432001d', 'authenticated',
  $q$update public.messages set body = 'edited' where conversation_id = '{conv}'$q$);

select pg_temp.t('Cannot mark messages as read directly', '42501', '7a5863b0-c149-40c2-9275-341dc699ee01', 'authenticated',
  $q$update public.messages set read_at = now() where conversation_id = '{conv}'$q$);

select pg_temp.t('Cannot delete a message', '42501', '8ee4a5c5-1a13-43c5-bb01-7ea8f432001d', 'authenticated',
  $q$delete from public.messages where conversation_id = '{conv}'$q$);

-- ============================================================
-- 6. Message validation
-- ============================================================
select pg_temp.t('Empty/blank body is rejected', '23514', '8ee4a5c5-1a13-43c5-bb01-7ea8f432001d', 'authenticated',
  $q$insert into public.messages (conversation_id, sender_id, body) values ('{conv}', '8ee4a5c5-1a13-43c5-bb01-7ea8f432001d', '   ')$q$);

select pg_temp.t('4001-character body is rejected', '23514', '8ee4a5c5-1a13-43c5-bb01-7ea8f432001d', 'authenticated',
  $q$insert into public.messages (conversation_id, sender_id, body) values ('{conv}', '8ee4a5c5-1a13-43c5-bb01-7ea8f432001d', repeat('a', 4001))$q$);

select pg_temp.t('4000-character body is accepted', 'ok', '8ee4a5c5-1a13-43c5-bb01-7ea8f432001d', 'authenticated',
  $q$insert into public.messages (conversation_id, sender_id, body) values ('{conv}', '8ee4a5c5-1a13-43c5-bb01-7ea8f432001d', repeat('a', 4000))$q$);

select pg_temp.t('Preview is capped at 80 characters', '80', null, 'postgres',
  $q$select length(last_message_preview)::text from public.conversations where id = '{conv}'$q$);

-- ============================================================
-- 7. Client-generated ids (used for failed-send retry in Week 3)
-- ============================================================
select pg_temp.t('Client-supplied message id is accepted', 'ok', '8ee4a5c5-1a13-43c5-bb01-7ea8f432001d', 'authenticated',
  $q$insert into public.messages (id, conversation_id, sender_id, body) values ('00000000-0000-4000-8000-0000000000aa', '{conv}', '8ee4a5c5-1a13-43c5-bb01-7ea8f432001d', 'retry test')$q$);

select pg_temp.t('Reusing that id is rejected as a duplicate', '23505', '8ee4a5c5-1a13-43c5-bb01-7ea8f432001d', 'authenticated',
  $q$insert into public.messages (id, conversation_id, sender_id, body) values ('00000000-0000-4000-8000-0000000000aa', '{conv}', '8ee4a5c5-1a13-43c5-bb01-7ea8f432001d', 'retry test')$q$);

-- ============================================================
-- 7b. Last-message timestamps and the ordering guard
-- (created_at defaults are covered implicitly: every insert above omits it
--  and the column is NOT NULL.)
-- ============================================================
select pg_temp.t('last_message_at is set once messages exist', 'true', null, 'postgres',
  $q$select (last_message_at is not null)::text from public.conversations where id = '{conv}'$q$);

insert into ctx
select 'lma_before', last_message_at::text
  from public.conversations where id = (select v::uuid from ctx where k = 'conv');

insert into ctx
select 'preview_before', last_message_preview
  from public.conversations where id = (select v::uuid from ctx where k = 'conv');

select pg_temp.t('Insert a backdated message (as admin)', 'ok', null, 'postgres',
  $q$insert into public.messages (conversation_id, sender_id, body, created_at) values ('{conv}', '8ee4a5c5-1a13-43c5-bb01-7ea8f432001d', 'old message', now() - interval '1 day')$q$);

insert into test_results (test, expected, actual)
select 'A backdated message does NOT overwrite the newer preview', 'unchanged',
       case when c.last_message_preview is not distinct from (select v from ctx where k = 'preview_before')
            then 'unchanged' else 'changed' end
  from public.conversations c where c.id = (select v::uuid from ctx where k = 'conv');

insert into test_results (test, expected, actual)
select 'A backdated message does NOT move last_message_at', 'unchanged',
       case when c.last_message_at::text = (select v from ctx where k = 'lma_before')
            then 'unchanged' else 'changed' end
  from public.conversations c where c.id = (select v::uuid from ctx where k = 'conv');

select pg_temp.t('Insert a newer-dated message (as admin)', 'ok', null, 'postgres',
  $q$insert into public.messages (conversation_id, sender_id, body, created_at) values ('{conv}', '7a5863b0-c149-40c2-9275-341dc699ee01', 'newer message', now() + interval '1 hour')$q$);

select pg_temp.t('A newer message DOES update the preview', 'newer message', null, 'postgres',
  $q$select last_message_preview from public.conversations where id = '{conv}'$q$);

insert into test_results (test, expected, actual)
select 'A newer message advances last_message_at to its created_at', 'advanced',
       case when c.last_message_at = (select max(m.created_at) from public.messages m where m.conversation_id = c.id)
             and c.last_message_at::text <> (select v from ctx where k = 'lma_before')
            then 'advanced' else 'not advanced' end
  from public.conversations c where c.id = (select v::uuid from ctx where k = 'conv');

-- ============================================================
-- 8. Table constraints (run as admin; these guard the data itself)
-- ============================================================
select pg_temp.t('Non-canonical pair order is rejected', '23514', null, 'postgres',
  $q$insert into public.conversations (user_a, user_b) values (greatest('8ee4a5c5-1a13-43c5-bb01-7ea8f432001d'::uuid,'7a5863b0-c149-40c2-9275-341dc699ee01'::uuid), least('8ee4a5c5-1a13-43c5-bb01-7ea8f432001d'::uuid,'7a5863b0-c149-40c2-9275-341dc699ee01'::uuid))$q$);

select pg_temp.t('A conversation with yourself is rejected', '23514', null, 'postgres',
  $q$insert into public.conversations (user_a, user_b) values ('8ee4a5c5-1a13-43c5-bb01-7ea8f432001d', '8ee4a5c5-1a13-43c5-bb01-7ea8f432001d')$q$);

select pg_temp.t('A duplicate pair is rejected', '23505', null, 'postgres',
  $q$insert into public.conversations (user_a, user_b) values (least('8ee4a5c5-1a13-43c5-bb01-7ea8f432001d'::uuid,'7a5863b0-c149-40c2-9275-341dc699ee01'::uuid), greatest('8ee4a5c5-1a13-43c5-bb01-7ea8f432001d'::uuid,'7a5863b0-c149-40c2-9275-341dc699ee01'::uuid))$q$);

-- ============================================================
-- Clean up test data, then show results
-- ============================================================
delete from public.conversations
 where user_a in ('8ee4a5c5-1a13-43c5-bb01-7ea8f432001d', '7a5863b0-c149-40c2-9275-341dc699ee01') and user_b in ('8ee4a5c5-1a13-43c5-bb01-7ea8f432001d', '7a5863b0-c149-40c2-9275-341dc699ee01');

select n, test, expected, actual,
       case when expected = actual then 'PASS' else 'FAIL' end as result
  from test_results
 order by n;
