create or replace function public.get_inbox()
returns table (
  conversation_id      uuid,
  other_user_id        uuid,
  other_username       text,
  other_display_name   text,
  other_avatar_color   text,
  last_message_at      timestamptz,
  last_message_preview text,
  unread_count         integer
)
language sql
stable
security invoker
set search_path = ''
as $$
  select
    c.id,
    p.id,
    p.username,
    p.display_name,
    p.avatar_color,
    c.last_message_at,
    c.last_message_preview,
    coalesce(u.n, 0)::integer
  from public.conversations c
  join public.profiles p
    on p.id = case
      when c.user_a = auth.uid() then c.user_b
      else c.user_a
    end
  left join lateral (
    select count(*) as n
    from public.messages m
    where m.conversation_id = c.id
      and m.sender_id <> auth.uid()
      and m.read_at is null
  ) u on true
  where (c.user_a = auth.uid() or c.user_b = auth.uid())
    and c.last_message_at is not null
  order by c.last_message_at desc, c.id desc;
$$;

revoke all on function public.get_inbox() from public, anon;
grant execute on function public.get_inbox() to authenticated;
