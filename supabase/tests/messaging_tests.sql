-- Run in the Supabase SQL editor after the setup scripts, in a dedicated test project.
-- Create profiles for msg_test_a, msg_test_b and msg_test_c before running.
-- All test data is created in this transaction and discarded by the final ROLLBACK.
begin;

drop table if exists pg_temp.test_results;
drop table if exists pg_temp.ctx;
create temp table test_results (n serial primary key, test text, expected text, actual text);
create temp table ctx (k text primary key, v text);

-- Refuse to use missing, overlapping, or already-used test accounts.
do $$
declare
  v_a uuid;
  v_b uuid;
  v_c uuid;
  v_missing uuid;
  v_message uuid;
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

  select count(*) into v_count from public.profiles where username = 'msg_test_c';
  if v_count <> 1 then
    raise exception 'SETUP FAIL: expected exactly one profile named msg_test_c. The transaction is aborted; run ROLLBACK; before correcting fixtures and rerunning.';
  end if;
  select id into v_c from public.profiles where username = 'msg_test_c';

  if v_a = v_b or v_a = v_c or v_b = v_c then
    raise exception 'SETUP FAIL: messaging test accounts must be distinct. The transaction is aborted; run ROLLBACK; before correcting fixtures and rerunning.';
  end if;

  if exists (
    select 1
      from public.conversations
     where user_a in (v_a, v_b, v_c)
        or user_b in (v_a, v_b, v_c)
  ) then
    raise exception 'SETUP FAIL: messaging test accounts must not have existing conversations. The transaction is aborted; run ROLLBACK; before correcting fixtures and rerunning.';
  end if;

  loop
    v_missing := gen_random_uuid();
    exit when not exists (select 1 from public.profiles where id = v_missing);
  end loop;
  v_message := gen_random_uuid();

  perform set_config('jibonge.test_user_a', v_a::text, true);
  perform set_config('jibonge.test_user_b', v_b::text, true);
  perform set_config('jibonge.test_user_c', v_c::text, true);
  perform set_config('jibonge.test_missing_user', v_missing::text, true);
  perform set_config('jibonge.test_message_id', v_message::text, true);
end;
$$;

-- Runs one statement as a given user/role and returns 'ok', the SQLSTATE of the
-- error (42501 = permission denied / RLS, 23514 = check violation, 23505 = duplicate),
-- or the value of a select. Fixture and generated-ID tokens are replaced per run.
create or replace function pg_temp.try_as(p_uid text, p_role text, p_stmt text)
returns text
language plpgsql
as $$
declare
  res text;
  v_error text;
  v_uid text;
  v_original_role text := current_user;
  v_previous_claims text := current_setting('request.jwt.claims', true);
  v_previous_sub text := current_setting('request.jwt.claim.sub', true);
  v_claims text;
  sql text := p_stmt;
begin
  v_uid := case p_uid
    when '{user_a}' then current_setting('jibonge.test_user_a')
    when '{user_b}' then current_setting('jibonge.test_user_b')
    when '{user_c}' then current_setting('jibonge.test_user_c')
    else p_uid
  end;

  sql := replace(sql, '{conv}', coalesce(current_setting('jibonge.conv', true), ''));
  sql := replace(sql, '{user_a}', current_setting('jibonge.test_user_a'));
  sql := replace(sql, '{user_b}', current_setting('jibonge.test_user_b'));
  sql := replace(sql, '{user_c}', current_setting('jibonge.test_user_c'));
  sql := replace(sql, '{missing_user}', current_setting('jibonge.test_missing_user'));
  sql := replace(sql, '{message_id}', current_setting('jibonge.test_message_id'));

  begin
    v_claims := case
      when v_uid is null then json_build_object('role', p_role)::text
      else json_build_object('sub', v_uid, 'role', p_role)::text
    end;
    perform set_config('request.jwt.claims', v_claims, true);
    perform set_config('request.jwt.claim.sub', coalesce(v_uid, ''), true);
    execute format('set local role %I', p_role);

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

    execute format('set local role %I', v_original_role);
    if v_previous_claims is null then
      execute 'reset request.jwt.claims';
    else
      perform set_config('request.jwt.claims', v_previous_claims, true);
    end if;
    if v_previous_sub is null then
      execute 'reset request.jwt.claim.sub';
    else
      perform set_config('request.jwt.claim.sub', v_previous_sub, true);
    end if;
  exception when others then
    v_error := sqlstate;
    execute format('set local role %I', v_original_role);
    if v_previous_claims is null then
      execute 'reset request.jwt.claims';
    else
      perform set_config('request.jwt.claims', v_previous_claims, true);
    end if;
    if v_previous_sub is null then
      execute 'reset request.jwt.claim.sub';
    else
      perform set_config('request.jwt.claim.sub', v_previous_sub, true);
    end if;
    res := v_error;
  end;
  return res;
end;
$$;

create or replace function pg_temp.t(p_test text, p_expected text, p_uid text, p_role text, p_stmt text)
returns void
language plpgsql
as $$
begin
  insert into test_results (test, expected, actual)
  values (p_test, p_expected, pg_temp.try_as(p_uid, p_role, p_stmt));
end;
$$;

create or replace function pg_temp.require_uuid(p_value text, p_label text)
returns uuid
language plpgsql
as $$
declare
  v_uuid uuid;
begin
  if p_value is null then
    raise exception 'TEST SETUP FAIL: % returned NULL instead of a UUID. The transaction is aborted; run ROLLBACK; before rerunning.', p_label;
  end if;

  begin
    v_uuid := p_value::uuid;
  exception when invalid_text_representation then
    raise exception 'TEST SETUP FAIL: % returned invalid UUID "%". The transaction is aborted; run ROLLBACK; before rerunning.', p_label, p_value;
  end;

  return v_uuid;
end;
$$;

-- ============================================================
-- 1. Create-or-get conversation
-- ============================================================
select pg_temp.t('Signed-out user cannot call create-or-get', '42501', null, 'anon',
  $q$select public.get_or_create_conversation('{user_b}')::text$q$);

insert into ctx values ('conv',
  pg_temp.require_uuid(
    pg_temp.try_as('{user_a}', 'authenticated', $q$select public.get_or_create_conversation('{user_b}')::text$q$),
    'A creating a conversation with B'
  )::text);
insert into test_results (test, expected, actual)
select 'A creates a conversation with B', 'uuid',
       case when v ~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'
            then 'uuid' else v end
  from ctx where k = 'conv';
select set_config('jibonge.conv', (select v from ctx where k = 'conv'), true);

insert into ctx values ('conv_b',
  pg_temp.try_as('{user_b}', 'authenticated', $q$select public.get_or_create_conversation('{user_a}')::text$q$));
insert into test_results (test, expected, actual)
select 'B gets the same conversation from the other side', 'same id',
       case
         when (select v from ctx where k = 'conv_b') is null
           or (select v from ctx where k = 'conv_b') !~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'
           then 'invalid UUID: ' || coalesce((select v from ctx where k = 'conv_b'), 'NULL')
         when (select v from ctx where k = 'conv_b') = (select v from ctx where k = 'conv')
           then 'same id'
         else 'different: ' || (select v from ctx where k = 'conv_b')
       end;

insert into ctx values ('conv_a2',
  pg_temp.try_as('{user_a}', 'authenticated', $q$select public.get_or_create_conversation('{user_b}')::text$q$));
insert into test_results (test, expected, actual)
select 'A calling twice returns the same conversation', 'same id',
       case
         when (select v from ctx where k = 'conv_a2') is null
           or (select v from ctx where k = 'conv_a2') !~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'
           then 'invalid UUID: ' || coalesce((select v from ctx where k = 'conv_a2'), 'NULL')
         when (select v from ctx where k = 'conv_a2') = (select v from ctx where k = 'conv')
           then 'same id'
         else 'different'
       end;

select pg_temp.t('Only one conversation exists for the pair', '1', null, 'postgres',
  $q$select count(*)::text from public.conversations where user_a in ('{user_a}','{user_b}') and user_b in ('{user_a}','{user_b}')$q$);

select pg_temp.t('Cannot start a conversation with yourself', '22023', '{user_a}', 'authenticated',
  $q$select public.get_or_create_conversation('{user_a}')::text$q$);

select pg_temp.t('Cannot start a conversation with a user that does not exist', 'P0002', '{user_a}', 'authenticated',
  $q$select public.get_or_create_conversation('{missing_user}')::text$q$);

-- ============================================================
-- 2. Direct table access
-- ============================================================
select pg_temp.t('A cannot insert a conversation directly', '42501', '{user_a}', 'authenticated',
  $q$insert into public.conversations (user_a, user_b) values (least('{user_a}'::uuid,'{user_c}'::uuid), greatest('{user_a}'::uuid,'{user_c}'::uuid))$q$);

select pg_temp.t('Signed-out user cannot read conversations', '42501', null, 'anon',
  $q$select count(*)::text from public.conversations$q$);

select pg_temp.t('Signed-out user cannot read messages', '42501', null, 'anon',
  $q$select count(*)::text from public.messages$q$);

-- ============================================================
-- 3. Sending and reading messages
-- ============================================================
select pg_temp.t('A sends a message as self', 'ok', '{user_a}', 'authenticated',
  $q$insert into public.messages (conversation_id, sender_id, body) values ('{conv}', '{user_a}', '  Hey!   Are you free later?  ')$q$);

select pg_temp.t('Preview is trimmed and whitespace-collapsed', 'Hey! Are you free later?', null, 'postgres',
  $q$select last_message_preview from public.conversations where id = '{conv}'$q$);

select pg_temp.t('B can see A''s message', '1', '{user_b}', 'authenticated',
  $q$select count(*)::text from public.messages where conversation_id = '{conv}'$q$);

select pg_temp.t('B replies as self', 'ok', '{user_b}', 'authenticated',
  $q$insert into public.messages (conversation_id, sender_id, body) values ('{conv}', '{user_b}', 'Yeah, what''s up? 😊')$q$);

select pg_temp.t('Preview updates to the latest message', 'Yeah, what''s up? 😊', null, 'postgres',
  $q$select last_message_preview from public.conversations where id = '{conv}'$q$);

select pg_temp.t('A sees both messages', '2', '{user_a}', 'authenticated',
  $q$select count(*)::text from public.messages where conversation_id = '{conv}'$q$);

-- ============================================================
-- 4. Spoofing and strangers
-- ============================================================
select pg_temp.t('A cannot send as B (spoofed sender_id)', '42501', '{user_a}', 'authenticated',
  $q$insert into public.messages (conversation_id, sender_id, body) values ('{conv}', '{user_b}', 'spoofed')$q$);

select pg_temp.t('Stranger sees 0 conversations', '0', '{user_c}', 'authenticated',
  $q$select count(*)::text from public.conversations$q$);

select pg_temp.t('Stranger sees 0 messages', '0', '{user_c}', 'authenticated',
  $q$select count(*)::text from public.messages$q$);

select pg_temp.t('Stranger cannot send into A and B''s conversation', '42501', '{user_c}', 'authenticated',
  $q$insert into public.messages (conversation_id, sender_id, body) values ('{conv}', '{user_c}', 'hello?')$q$);

-- ============================================================
-- 5. Locked-down columns and operations
-- ============================================================
select pg_temp.t('Cannot insert a message with read_at pre-set', '42501', '{user_a}', 'authenticated',
  $q$insert into public.messages (conversation_id, sender_id, body, read_at) values ('{conv}', '{user_a}', 'x', now())$q$);

select pg_temp.t('Cannot insert a message with a fake created_at', '42501', '{user_a}', 'authenticated',
  $q$insert into public.messages (conversation_id, sender_id, body, created_at) values ('{conv}', '{user_a}', 'x', now() - interval '1 day')$q$);

select pg_temp.t('Cannot edit a message', '42501', '{user_a}', 'authenticated',
  $q$update public.messages set body = 'edited' where conversation_id = '{conv}'$q$);

select pg_temp.t('Cannot mark messages as read directly', '42501', '{user_b}', 'authenticated',
  $q$update public.messages set read_at = now() where conversation_id = '{conv}'$q$);

select pg_temp.t('Cannot delete a message', '42501', '{user_a}', 'authenticated',
  $q$delete from public.messages where conversation_id = '{conv}'$q$);

-- ============================================================
-- 6. Message validation
-- ============================================================
select pg_temp.t('Empty/blank body is rejected', '23514', '{user_a}', 'authenticated',
  $q$insert into public.messages (conversation_id, sender_id, body) values ('{conv}', '{user_a}', '   ')$q$);

select pg_temp.t('4001-character body is rejected', '23514', '{user_a}', 'authenticated',
  $q$insert into public.messages (conversation_id, sender_id, body) values ('{conv}', '{user_a}', repeat('a', 4001))$q$);

select pg_temp.t('4000-character body is accepted', 'ok', '{user_a}', 'authenticated',
  $q$insert into public.messages (conversation_id, sender_id, body) values ('{conv}', '{user_a}', repeat('a', 4000))$q$);

select pg_temp.t('Preview is capped at 80 characters', '80', null, 'postgres',
  $q$select length(last_message_preview)::text from public.conversations where id = '{conv}'$q$);

-- ============================================================
-- 7. Client-generated ids (used for failed-send retry in Week 3)
-- ============================================================
select pg_temp.t('Client-supplied message id is accepted', 'ok', '{user_a}', 'authenticated',
  $q$insert into public.messages (id, conversation_id, sender_id, body) values ('{message_id}', '{conv}', '{user_a}', 'retry test')$q$);

select pg_temp.t('Reusing that id is rejected as a duplicate', '23505', '{user_a}', 'authenticated',
  $q$insert into public.messages (id, conversation_id, sender_id, body) values ('{message_id}', '{conv}', '{user_a}', 'retry test')$q$);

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
  $q$insert into public.messages (conversation_id, sender_id, body, created_at) values ('{conv}', '{user_a}', 'old message', now() - interval '1 day')$q$);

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
  $q$insert into public.messages (conversation_id, sender_id, body, created_at) values ('{conv}', '{user_b}', 'newer message', now() + interval '1 hour')$q$);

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
  $q$insert into public.conversations (user_a, user_b) values (greatest('{user_a}'::uuid,'{user_b}'::uuid), least('{user_a}'::uuid,'{user_b}'::uuid))$q$);

select pg_temp.t('A conversation with yourself is rejected', '23514', null, 'postgres',
  $q$insert into public.conversations (user_a, user_b) values ('{user_a}', '{user_a}')$q$);

select pg_temp.t('A duplicate pair is rejected', '23505', null, 'postgres',
  $q$insert into public.conversations (user_a, user_b) values (least('{user_a}'::uuid,'{user_b}'::uuid), greatest('{user_a}'::uuid,'{user_b}'::uuid))$q$);

-- ============================================================
-- Show results, then discard every test-created row.
-- ============================================================
select n, test, expected, actual,
       case when expected is not distinct from actual then 'PASS' else 'FAIL' end as result
  from test_results
 order by case when expected is distinct from actual then 0 else 1 end, n;

select count(*) as total_tests,
       count(*) filter (where expected is distinct from actual) as failed_tests,
       case when count(*) filter (where expected is distinct from actual) = 0
            then 'ALL TESTS PASSED' else 'FAIL' end as summary
  from test_results;

rollback;
