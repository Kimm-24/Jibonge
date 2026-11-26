-- day2_schema_rls.sql
-- Jibonge Day 2: tables, RLS, grants, last-message trigger, create-or-get function.
-- Supersedes schema_draft.sql. Review first, then run ONCE in the Supabase SQL editor.
-- Day 3 tests all of this before any app code depends on it.

-- ============================================================
-- 1. conversations
-- One row per pair of users, stored in canonical order (user_a < user_b).
-- ============================================================
create table public.conversations (
  id                   uuid primary key default gen_random_uuid(),
  user_a               uuid not null references public.profiles(id) on delete cascade,
  user_b               uuid not null references public.profiles(id) on delete cascade,
  created_at           timestamptz not null default now(),

  -- Kept up to date by the trigger in section 5 (used by the Week 2 inbox).
  last_message_at      timestamptz,
  last_message_preview text,

  constraint conversations_distinct_users   check (user_a <> user_b),
  constraint conversations_canonical_order  check (user_a < user_b),
  constraint conversations_unique_pair      unique (user_a, user_b)
);

-- nulls last: empty conversations (no messages yet) sort after ones with messages.
-- The Week 2 inbox query must use: order by last_message_at desc nulls last
create index conversations_user_a_idx on public.conversations (user_a, last_message_at desc nulls last);
create index conversations_user_b_idx on public.conversations (user_b, last_message_at desc nulls last);

-- ============================================================
-- 2. messages
-- ============================================================
create table public.messages (
  id               uuid primary key default gen_random_uuid(),
  conversation_id  uuid not null references public.conversations(id) on delete cascade,
  sender_id        uuid not null references public.profiles(id) on delete cascade,
  body             text not null,
  created_at       timestamptz not null default now(),
  read_at          timestamptz,  -- null = unread; set only by the recipient (Week 2 RPC)

  constraint messages_body_not_empty  check (length(btrim(body)) > 0),
  constraint messages_body_max_length check (length(body) <= 4000)
);

create index messages_conversation_created_idx
  on public.messages (conversation_id, created_at desc);

create index messages_unread_idx
  on public.messages (conversation_id, sender_id)
  where read_at is null;

-- ============================================================
-- 3. Row Level Security
-- ============================================================
alter table public.conversations enable row level security;
alter table public.messages      enable row level security;

-- conversations: participants can read. No insert/update/delete policies on
-- purpose: conversations are created only by get_or_create_conversation() below.
create policy "participants can read conversations"
  on public.conversations for select
  to authenticated
  using ( (select auth.uid()) in (user_a, user_b) );

-- messages: read only inside your own conversations.
create policy "participants can read messages"
  on public.messages for select
  to authenticated
  using (
    exists (
      select 1 from public.conversations c
      where c.id = messages.conversation_id
        and (select auth.uid()) in (c.user_a, c.user_b)
    )
  );

-- messages: send only as yourself, and only inside your own conversations.
create policy "participants can send messages"
  on public.messages for insert
  to authenticated
  with check (
    sender_id = (select auth.uid())
    and exists (
      select 1 from public.conversations c
      where c.id = messages.conversation_id
        and (select auth.uid()) in (c.user_a, c.user_b)
    )
  );

-- No UPDATE or DELETE policies on messages: nobody can edit or delete from the client.
-- Marking messages read (Week 2) will go through a dedicated RPC.

-- ============================================================
-- 4. Grants (least privilege, on top of RLS)
-- ============================================================
-- Start from zero: remove every default privilege (including TRUNCATE,
-- REFERENCES and TRIGGER, which RLS does not govern).
-- Do not touch service_role.
revoke all on public.conversations from public, anon, authenticated;
revoke all on public.messages      from public, anon, authenticated;

-- Then grant only what the app needs. Reads are further restricted by RLS.
grant select on public.conversations to authenticated;
grant select on public.messages      to authenticated;

-- Clients may supply only these columns when sending. This stops anyone from
-- inserting a message with a fake created_at or a pre-set read_at.
grant insert (id, conversation_id, sender_id, body) on public.messages to authenticated;

-- Conversations are never written directly: only get_or_create_conversation() does that.

-- ============================================================
-- 5. Keep the conversation's last message up to date
-- ============================================================
create function public.handle_new_message()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  update public.conversations
     set last_message_at      = new.created_at,
         last_message_preview = left(btrim(regexp_replace(new.body, '\s+', ' ', 'g')), 80)
   where id = new.conversation_id
     and (last_message_at is null or last_message_at <= new.created_at);
  -- the guard stops an older, late-committing message from overwriting a newer one
  return new;
end;
$$;

create trigger on_message_created
  after insert on public.messages
  for each row execute function public.handle_new_message();

-- Only the trigger should ever run this; it is not callable from the API.
revoke all on function public.handle_new_message() from public, anon, authenticated;

-- ============================================================
-- 6. Create-or-get conversation
-- Call from the app: supabase.rpc("get_or_create_conversation", { other_user_id })
-- Returns the conversation id. Safe against double taps and races.
-- ============================================================
create function public.get_or_create_conversation(other_user_id uuid)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  me      uuid := auth.uid();
  a       uuid;
  b       uuid;
  conv_id uuid;
begin
  if me is null then
    raise exception 'Not authenticated' using errcode = '28000';
  end if;
  if other_user_id is null or other_user_id = me then
    raise exception 'Invalid user' using errcode = '22023';
  end if;
  if not exists (select 1 from public.profiles where id = other_user_id) then
    raise exception 'User not found' using errcode = 'P0002';
  end if;

  a := least(me, other_user_id);
  b := greatest(me, other_user_id);

  insert into public.conversations (user_a, user_b)
  values (a, b)
  on conflict (user_a, user_b) do nothing
  returning id into conv_id;

  if conv_id is null then
    select id into conv_id
      from public.conversations
     where user_a = a and user_b = b;
  end if;

  return conv_id;
end;
$$;

revoke all     on function public.get_or_create_conversation(uuid) from public, anon;
grant  execute on function public.get_or_create_conversation(uuid) to authenticated;

-- ============================================================
-- Week 2 (NOT now): enable Realtime for messages
--   alter publication supabase_realtime add table public.messages;
-- ============================================================
