# Jibonge

A mobile, one-to-one messaging app built with React Native, Expo and Supabase.

Jibonge is a small, complete messaging product: sign up, find a person, and chat with them one-to-one, with messages stored in a database, delivered in real time and protected by row-level security. It is not trying to match WhatsApp feature for feature.

**Status:** Week 2 complete. Real-time delivery, the live inbox and read/unread state all work, and the app builds and installs as a standalone Android APK through EAS. Failed-send retry, pagination, "Seen" and profile editing are next.

## Features

**Working now**

- Sign up, log in and log out, with the session kept between launches
- Unique usernames, with an availability check on sign up
- Profile screen (name, @username, bio, email, join date)
- Search for people by name or username (partial match, excludes yourself)
- Start or reopen a one-to-one conversation (never creates duplicates)
- Send and read text messages with timestamps, saved to the database
- Real-time delivery: a message appears on the other device without refreshing
- Catch-up after a gap: the chat and inbox refetch when the app returns to the foreground or the connection reconnects
- Inbox with the other person's name, latest-message preview, timestamp and a yellow unread count, newest conversation first
- Live inbox: rows move to the top and badges update as messages arrive
- Read state: opening a chat marks the other person's messages as read, only while the app is in the foreground
- Optimistic sending, with loading, empty and error states

**Planned**

- Failed-send retry, pagination of older messages, "Seen" status, profile editing
- Backend tests for the final build, demo accounts, README polish

**Stretch, only if time allows:** online presence, unread total on the Chats tab.

**Deliberately out of scope:** group chats, voice and video calls, stories, media and file sharing, message editing and deletion, typing indicators, push notifications. End-to-end encryption is **not** implemented, and the app does not claim it.

## Tech stack

| Area     | Tool                                                   |
| -------- | ------------------------------------------------------ |
| App      | React Native, Expo, Expo Router (typed routes)         |
| Styling  | NativeWind (Tailwind CSS v4), Nunito font              |
| Backend  | Supabase: Auth, Postgres, Row Level Security, Realtime |
| Builds   | EAS Build (Android APK)                                |
| Language | TypeScript                                             |

## Getting started

### 1. Prerequisites

- Node.js and npm
- A Supabase project
- A phone with the Expo Go app, or an emulator

### 2. Install

```bash
git clone https://github.com/Kimm-24/Jibonge.git
cd Jibonge
npm install
```

### 3. Environment variables

Create a `.env` file in the project root (it is git-ignored) with your Supabase project URL and publishable key:

```
EXPO_PUBLIC_SUPABASE_URL=https://your-project.supabase.co
EXPO_PUBLIC_SUPABASE_ANON_KEY=your-publishable-key
```

Use the publishable (anon) key only. Never put a secret or service-role key in the app.

### 4. Set up Supabase

1. In **Authentication → Providers**, enable Email. For local development, turn **Confirm email** off.
2. In the SQL editor, run the setup files in this order:
   1. `01_profiles.sql` creates the `profiles` table, its policies, the signup trigger and the username check
   2. `02_messaging.sql` creates `conversations` and `messages`, their policies, grants, trigger and the create-or-get function
   3. `03_realtime_and_read.sql` adds `messages` to the Realtime publication (safe to re-run) and creates `mark_conversation_read`
   4. `04_get_inbox.sql` creates `get_inbox`
   5. `05_profile_grants.sql` limits which profile columns signed-in users can update
   6. `06_profile_constraints.sql` adds profile field constraints

   `02_messaging.sql` creates schema objects and is intended to run once on a fresh project. The SQL files under `supabase/tests/` are tests, not setup migrations.

### 5. Run

```bash
npx expo start -c
```

Scan the QR code with Expo Go. The `-c` flag clears the cache, which matters after adding routes.

If the app does not change after an edit, reload it (shake the phone and choose Reload, or press `r` in the terminal) before debugging.

## Building an installable Android app (EAS)

The app is built in the cloud with EAS, so it runs without a laptop or Expo Go.

1. Install and log in: `npm install -g eas-cli`, then `npx eas-cli login`
2. The project is already linked (`app.json` holds the EAS project id and the Android package name) and `eas.json` has a `preview` profile that produces an installable `.apk`
3. EAS builds on Expo's servers and cannot see your local `.env`, so give it the two public variables once, for the `preview` environment:

   ```bash
   npx eas-cli env:set --name EXPO_PUBLIC_SUPABASE_URL --value "https://your-project.supabase.co" --environment preview --visibility plaintext
   npx eas-cli env:set --name EXPO_PUBLIC_SUPABASE_ANON_KEY --value "your-publishable-key" --environment preview --visibility plaintext
   ```

4. Build: `npx eas-cli build --platform android --profile preview`. On the first build, let EAS generate the Android keystore.
5. Open the download link on an Android phone and install the file.

Both variables are bundled into the app, so they are public by design. Never add the service-role key here.

## Project structure

```
src/
  app/
    _layout.tsx        Root layout: fonts, session, route protection
    (auth)/            log_in, sign_up
    (tabs)/            index (Chats inbox), profile
    new_chat.tsx       Search for a person and start a chat
    chat/[id].tsx      The conversation screen
  components/          Button, FormField, AuthLayout, Avatar, MessageBubble, InboxRow
  lib/
    supabase.ts        Supabase client
    format_time.ts     Inbox timestamps and same-minute check
global.css             Tailwind theme tokens (colors, type scale, radii)
eas.json               EAS build profiles
supabase/              SQL for the database, and tests in supabase/tests/
```

## How it works

**Auth and routing.** The root layout reads the saved session and uses `Stack.Protected`: signed-out users can only reach the auth screens, and signed-in users can only reach the app. Logging in or out redirects automatically, so no screen redirects by hand.

**Data model.**

- `profiles`: one row per user (`id`, `username`, `display_name`, `bio`, `avatar_color`, `created_at`). A trigger creates it when an account is created.
- `conversations`: one row per pair of users. The pair is stored in a fixed order (`user_a < user_b`) with a unique constraint, so the same two people can never have two conversations. It also holds `last_message_at` and a short preview.
- `messages`: `conversation_id`, `sender_id`, `body`, `created_at` and a nullable `read_at` (null means unread).

**Real-time.** Supabase Realtime publishes changes to `messages`, and row-level security still decides who receives each event. The open chat subscribes to new messages for its conversation, and the inbox subscribes to message changes while it is on screen. Realtime does not replay what was missed, so both screens refetch when the subscription connects and when the app returns to the foreground. Incoming rows are merged with what is on screen by message id, so a sender's own message, a refetch and a live event never produce duplicates. The inbox collapses a burst of events into a single refetch.

**Inbox.** `get_inbox()` returns every conversation for the signed-in user in one query: the other person's details, the preview, the timestamp and the unread count. It runs with the caller's own permissions, so row-level security applies, and conversations with no messages are hidden.

**Read state.** `mark_conversation_read(conversation_id)` is the only way `read_at` is ever set. It identifies the caller from their session, refuses people who are not in the conversation, and only touches messages the caller did not send. The app calls it when a chat opens and when a message arrives while the chat is open, and only while the app is in the foreground.

**Security (Row Level Security).**

- Only the two participants can read a conversation or its messages.
- You can only send a message as yourself, inside your own conversations.
- Messages cannot be edited or deleted from the client.
- Clients can only supply `id`, `conversation_id`, `sender_id` and `body` when sending, so timestamps and `read_at` cannot be faked.
- Conversations are created only through the `get_or_create_conversation` function, which is safe against double taps and races.
- The functions that run with elevated rights (`mark_conversation_read`, `get_or_create_conversation`) take identity from the session, never from a parameter.

**Design decisions worth knowing.**

- Message ids are generated on the device, so a failed send can be retried without creating a duplicate.
- The chat list is inverted (newest first), which keeps the latest message at the bottom and prepares for loading older messages in pages.
- A trigger keeps `last_message_at` and a short preview on each conversation for the inbox.
- A timestamp shows under the last bubble of each run of messages from the same sender within the same minute.

## Testing

Run SQL tests only in a dedicated test Supabase project. Run each rollback-based script as one complete execution; do not run selected statements from the middle of a script.

- `supabase/tests/week2_tests.sql`: 9 checks on `mark_conversation_read` (recipient only, never your own messages, strangers and signed-out users refused, `read_at` set once and never overwritten, message data untouched). Prints `ALL 9 TESTS PASSED`.
- `supabase/tests/week2_inbox_tests.sql`: 7 checks on `get_inbox` (own conversations only, empty chats hidden, unread counts, newest-first order, signed-out users blocked). Prints `ALL 7 INBOX TESTS PASSED`.
- `supabase/tests/week3_tests.sql`: 16 checks on profile update permissions and constraints, plus conversation creation. Prints `ALL 16 TESTS PASSED`.

The Week 2 tests expect test accounts named `owen_mwah`, `amara15` and `kimaniii`; the Week 3 tests expect `owen_mwah` and `amara15`.

- `supabase/tests/messaging_tests.sql`: checks conversation and messaging permissions, message validation, and the last-message trigger. It expects dedicated test accounts named `msg_test_a`, `msg_test_b` and `msg_test_c`. It verifies those fixtures and that none of them has an existing conversation before testing. All test-created rows are inside a transaction that ends in `ROLLBACK`; it does not delete existing conversations.

## Demo

Demo accounts and a build link will be added in the final week.

## Known limitations

- A message that saves but whose confirmation is lost can be sent twice on retry. Retry handling is planned.
- Only the 50 newest messages of a chat are loaded; pagination is planned.
- There is no online presence indicator yet.
- Expo Go loses its connection to the dev server in airplane mode, so reconnection is tested by backgrounding the app instead.
- Tested on Android through Expo Go; iOS has not been tested. The browser build is used only as a second test client.
