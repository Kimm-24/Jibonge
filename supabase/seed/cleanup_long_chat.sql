-- Cleanup script for messages created by seed_long_chat.sql.
-- Run as an administrator in the Supabase SQL Editor.

BEGIN;

DO $cleanup$
DECLARE
  v_amara_id uuid;
  v_kimani_id uuid;
  v_user_a uuid;
  v_user_b uuid;
  v_conversation_id uuid;
  v_delete_trigger_names text;
BEGIN
  SELECT id
    INTO v_amara_id
    FROM public.profiles
   WHERE lower(username) = 'amara15';

  IF v_amara_id IS NULL THEN
    RAISE EXCEPTION 'Cannot clean up long chat: profile username "amara15" was not found.';
  END IF;

  SELECT id
    INTO v_kimani_id
    FROM public.profiles
   WHERE lower(username) = 'kimaniii';

  IF v_kimani_id IS NULL THEN
    RAISE EXCEPTION 'Cannot clean up long chat: profile username "kimaniii" was not found.';
  END IF;

  IF v_amara_id = v_kimani_id THEN
    RAISE EXCEPTION 'Cannot clean up long chat: both usernames resolved to the same profile.';
  END IF;

  v_user_a := least(v_amara_id, v_kimani_id);
  v_user_b := greatest(v_amara_id, v_kimani_id);

  -- The repository schema defines no message DELETE trigger. Refuse to proceed
  -- if the live database has any non-internal DELETE trigger on messages.
  SELECT string_agg(format('%I', t.tgname), ', ' ORDER BY t.tgname)
    INTO v_delete_trigger_names
    FROM pg_catalog.pg_trigger AS t
   WHERE t.tgrelid = 'public.messages'::regclass
     AND NOT t.tgisinternal
     AND (t.tgtype::integer & 8) = 8;

  IF v_delete_trigger_names IS NOT NULL THEN
    RAISE EXCEPTION 'Refusing cleanup because public.messages has DELETE trigger(s): %.', v_delete_trigger_names;
  END IF;

  SELECT id
    INTO v_conversation_id
    FROM public.conversations
   WHERE user_a = v_user_a
     AND user_b = v_user_b;

  IF v_conversation_id IS NOT NULL THEN
    DELETE FROM public.messages
     WHERE conversation_id = v_conversation_id
       AND body ~ '^Seed [0-9]{3}: ';

    -- If no messages remain, both scalar subqueries return NULL.
    UPDATE public.conversations AS c
       SET last_message_at = (
             SELECT m.created_at
               FROM public.messages AS m
              WHERE m.conversation_id = v_conversation_id
              ORDER BY m.created_at DESC, m.id DESC
              LIMIT 1
           ),
           last_message_preview = (
             SELECT left(btrim(regexp_replace(m.body, '\s+', ' ', 'g')), 80)
               FROM public.messages AS m
              WHERE m.conversation_id = v_conversation_id
              ORDER BY m.created_at DESC, m.id DESC
              LIMIT 1
           )
     WHERE c.id = v_conversation_id;
  END IF;
END
$cleanup$;

WITH pair AS (
  SELECT c.id AS conversation_id
  FROM public.profiles AS amara
  CROSS JOIN public.profiles AS kimani
  LEFT JOIN public.conversations AS c
    ON c.user_a = least(amara.id, kimani.id)
   AND c.user_b = greatest(amara.id, kimani.id)
  WHERE lower(amara.username) = 'amara15'
    AND lower(kimani.username) = 'kimaniii'
),
message_counts AS (
  SELECT
    (count(m.id) FILTER (
      WHERE m.body ~ '^Seed [0-9]{3}: '
    ))::integer AS seed_messages_remaining,
    count(m.id)::integer AS total_messages_left
  FROM pair AS p
  LEFT JOIN public.messages AS m ON m.conversation_id = p.conversation_id
),
conversation_preview AS (
  SELECT c.last_message_preview
  FROM pair AS p
  LEFT JOIN public.conversations AS c ON c.id = p.conversation_id
)
SELECT
  message_counts.seed_messages_remaining,
  message_counts.total_messages_left,
  conversation_preview.last_message_preview AS new_preview
FROM message_counts
CROSS JOIN conversation_preview;

COMMIT;
