-- Run in the Supabase SQL Editor as admin, with the app closed on both phones:
-- these 130 inserts fire Realtime events.
-- If this script errors, the transaction is aborted; run ROLLBACK; before
-- anything else.
-- Expected result row: seed_message_count = 130; identical_timestamp_pairs = 4;
-- last_message_preview = 'Seed 130: It went well, thanks.' if no real message
-- is newer; unread_for_amara = 0 and unread_for_kimaniii = 0 if no real unread
-- messages exist.
-- If the conversation already has real messages, page boundaries shift by
-- that many messages.
-- This creates/reuses one conversation and inserts 130 read messages; it does
-- not update any message rows.

BEGIN;

DO $seed$
DECLARE
  v_amara_id uuid;
  v_kimani_id uuid;
  v_user_a uuid;
  v_user_b uuid;
  v_conversation_id uuid;
  v_inserted_count integer;
BEGIN
  SELECT id
    INTO v_amara_id
    FROM public.profiles
   WHERE lower(username) = 'amara15';

  IF v_amara_id IS NULL THEN
    RAISE EXCEPTION 'Cannot seed long chat: profile username "amara15" was not found.';
  END IF;

  SELECT id
    INTO v_kimani_id
    FROM public.profiles
   WHERE lower(username) = 'kimaniii';

  IF v_kimani_id IS NULL THEN
    RAISE EXCEPTION 'Cannot seed long chat: profile username "kimaniii" was not found.';
  END IF;

  IF v_amara_id = v_kimani_id THEN
    RAISE EXCEPTION 'Cannot seed long chat: both usernames resolved to the same profile.';
  END IF;

  v_user_a := least(v_amara_id, v_kimani_id);
  v_user_b := greatest(v_amara_id, v_kimani_id);

  INSERT INTO public.conversations (user_a, user_b)
  VALUES (v_user_a, v_user_b)
  ON CONFLICT (user_a, user_b) DO NOTHING;

  SELECT id
    INTO v_conversation_id
    FROM public.conversations
   WHERE user_a = v_user_a
     AND user_b = v_user_b;

  IF EXISTS (
    SELECT 1
      FROM public.messages
     WHERE conversation_id = v_conversation_id
       AND body ~ '^Seed [0-9]{3}: '
  ) THEN
    RAISE EXCEPTION 'Seed messages already exist in this conversation. Run supabase/seed/cleanup_long_chat.sql first.';
  END IF;

  WITH gaps AS (
    SELECT
      i,
      CASE
        WHEN i = 1 OR i IN (31, 43, 81, 105) THEN 0
        ELSE 300 + mod(i * 7919, 43200)
      END::numeric AS gap_weight
    FROM generate_series(1, 130) AS message_number(i)
  ),
  positions AS (
    SELECT
      i,
      sum(gap_weight) OVER (ORDER BY i) AS elapsed_weight,
      sum(gap_weight) OVER () AS total_weight
    FROM gaps
  ),
  run_numbers AS (
    SELECT
      i,
      ((i - 1) / 10) * 4
        + CASE
            WHEN mod(i - 1, 10) + 1 = 1 THEN 1
            WHEN mod(i - 1, 10) + 1 <= 4 THEN 2
            WHEN mod(i - 1, 10) + 1 <= 6 THEN 3
            ELSE 4
          END AS run_number
    FROM positions
  ),
  message_data AS (
    SELECT
      r.i,
      CASE WHEN r.run_number % 2 = 1 THEN v_user_a ELSE v_user_b END AS sender_id,
      'Seed ' || lpad(r.i::text, 3, '0') || ': ' AS message_prefix,
      (now() - interval '10 days')
        + interval '9 days 23 hours 49 minutes'
          * (p.elapsed_weight::double precision / p.total_weight::double precision) AS created_at
    FROM run_numbers r
    JOIN positions p USING (i)
  ),
  prepared_messages AS (
    SELECT
      i,
      sender_id,
      message_prefix
        || CASE
             WHEN i IN (12, 48, 88, 124) THEN
               left(
                 repeat(
                   'This long seeded message intentionally approaches the storage limit while exercising scrolling, wrapping, and chronological message history. ',
                   40
                 ),
                 3900 - length(message_prefix)
               )
             WHEN i IN (3, 17, 29, 46, 63, 81, 97, 116, 128) THEN
               CASE mod(i, 3)
                 WHEN 0 THEN 'I found the book you mentioned and left it by the window before heading out.'
                 WHEN 1 THEN 'The market was busy, but I picked up everything from the list.'
                 ELSE 'I will be there a little after six, so please save me a cup of tea.'
               END
             WHEN i IN (6, 34, 72, 109) THEN
               CASE i
                 WHEN 6 THEN 'Made it home safely 😊'
                 WHEN 34 THEN 'That was a lovely surprise! 🙌🏾'
                 WHEN 72 THEN 'The mangoes were perfect 🥭'
                 ELSE 'Good night, talk tomorrow 🌙'
               END
             ELSE
               CASE mod(i, 8)
                 WHEN 0 THEN 'On my way now.'
                 WHEN 1 THEN 'How did the meeting go?'
                 WHEN 2 THEN 'It went well, thanks.'
                 WHEN 3 THEN 'I saved you a piece.'
                 WHEN 4 THEN 'The rain finally stopped.'
                 WHEN 5 THEN 'I will call after lunch.'
                 WHEN 6 THEN 'That sounds good to me.'
                 ELSE 'See you soon.'
               END
           END AS body,
      created_at
    FROM message_data
  )
  INSERT INTO public.messages (
    conversation_id,
    sender_id,
    body,
    created_at,
    read_at
  )
  SELECT
    v_conversation_id,
    sender_id,
    body,
    created_at,
    created_at + interval '1 second'
  FROM prepared_messages
  ORDER BY i;

  GET DIAGNOSTICS v_inserted_count = ROW_COUNT;
  IF v_inserted_count <> 130 THEN
    RAISE EXCEPTION 'Long-chat seed expected to insert 130 messages but inserted %.', v_inserted_count;
  END IF;

  -- The INSERT trigger updates the conversation preview for each new message
  -- whose created_at is at least the stored last_message_at. Equal timestamps
  -- may update it more than once, so reconcile deterministically by (created_at, id).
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
END
$seed$;

WITH pair AS (
  SELECT
    c.id AS conversation_id,
    amara.id AS amara_id,
    kimani.id AS kimani_id
  FROM public.profiles AS amara
  CROSS JOIN public.profiles AS kimani
  JOIN public.conversations AS c
    ON c.user_a = least(amara.id, kimani.id)
   AND c.user_b = greatest(amara.id, kimani.id)
  WHERE lower(amara.username) = 'amara15'
    AND lower(kimani.username) = 'kimaniii'
),
seed_messages AS (
  SELECT m.id, m.created_at
  FROM public.messages AS m
  JOIN pair AS p ON p.conversation_id = m.conversation_id
  WHERE m.body ~ '^Seed [0-9]{3}: '
),
seed_stats AS (
  SELECT
    count(*)::integer AS seed_message_count,
    min(created_at) AS earliest_created_at,
    max(created_at) AS latest_created_at
  FROM seed_messages
),
identical_timestamps AS (
  SELECT coalesce(sum((message_count * (message_count - 1)) / 2), 0)::integer
           AS identical_timestamp_pairs
  FROM (
    SELECT count(*)::integer AS message_count
    FROM seed_messages
    GROUP BY created_at
    HAVING count(*) > 1
  ) AS timestamp_groups
),
unread_stats AS (
  SELECT
    count(m.id) FILTER (
      WHERE m.read_at IS NULL AND m.sender_id <> p.amara_id
    ) AS unread_for_amara,
    count(m.id) FILTER (
      WHERE m.read_at IS NULL AND m.sender_id <> p.kimani_id
    ) AS unread_for_kimaniii
  FROM pair AS p
  LEFT JOIN public.messages AS m ON m.conversation_id = p.conversation_id
)
SELECT
  p.conversation_id,
  s.seed_message_count,
  s.earliest_created_at,
  s.latest_created_at,
  t.identical_timestamp_pairs,
  c.last_message_preview,
  u.unread_for_amara,
  u.unread_for_kimaniii
FROM pair AS p
JOIN public.conversations AS c ON c.id = p.conversation_id
CROSS JOIN seed_stats AS s
CROSS JOIN identical_timestamps AS t
CROSS JOIN unread_stats AS u;

COMMIT;
