# Jibonge

A mobile, one-to-one messaging app built with React Native, Expo and Supabase.

Jibonge is a small, complete messaging product: sign up, find a person, and chat with them one-to-one, with messages stored in a database, delivered in real time and protected by row-level security. It is not trying to match WhatsApp feature for feature.

**Status:** Week 3 complete; preparing for final testing and refinement. Jibonge now supports authentication, user search, one-to-one messaging, real-time delivery, inbox and unread states, failed-message retry, older-message pagination, live read receipts (Seen), and profile editing. The backend messaging SQL test suite has passed all 41 checks. Full two-account end-to-end testing and final deployment are still pending.

## Features

**Working features**

- Sign up, log in and log out, with persistent sessions.
- Unique usernames and username availability checks.
- User profiles, including display name, username, bio and avatar colour.
- Search for users by display name or username.
- Start or reopen one-to-one conversations without creating duplicates.
- Send and receive text messages, saved to Supabase.
- Real-time message delivery.
- Inbox with conversation previews, timestamps and unread counts.
- Read/unread handling and live `Seen` receipts.
- Failed-message handling and retry.
- Pagination for older messages.
- Profile editing.
- Recovery and synchronization after interruptions.

**Still to validate**

- Complete the two-account messaging journey across separate devices or emulators.
- Verify reliability during real-world network interruptions and reconnections.
- Complete final build and deployment checks.

**Stretch, only if time allows:** online presence and an unread total on the Chats tab.

**Deliberately out of scope:** group chats, voice and video calls, stories, media and file sharing, message editing and deletion, typing indicators, and push notifications. End-to-end encryption is **not** implemented, and the app does not claim it.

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

```env
EXPO_PUBLIC_SUPABASE_URL=https://your-project.supabase.co
EXPO_PUBLIC_SUPABASE_ANON_KEY=your-publishable-key
```

Use the publishable (anon) key only. Never put a secret or service-role key in the app.

### 4. Set up Supabase

1. In **Authentication → Providers**, enable Email. For local development, turn **Confirm email** off.
2. Open **Supabase Dashboard → SQL Editor**.
3. Run the database setup files manually, in this order:
   1. `01_profiles.sql` — creates the `profiles` table, its policies, the signup trigger and the username check.
   2. `02_messaging.sql` — creates `conversations` and `messages`, their policies, grants, trigger and the create-or-get function.
   3. `03_realtime_and_read.sql` — adds `messages` to the Realtime publication and creates `mark_conversation_read`.
   4. `04_get_inbox.sql` — creates `get_inbox`.
   5. `05_profile_grants.sql` — limits which profile columns signed-in users can update.
   6. `06_profile_constraints.sql` — adds profile field constraints.

These files are database setup scripts, not tests. Apply them in order when setting up a fresh project. Some scripts create objects that are not intended to be run repeatedly, so do not rerun the entire sequence on an existing database without first checking what needs to be changed.

The SQL files under `supabase/tests/` are separate test scripts. They should be run manually in the Supabase SQL Editor.

### 5. Run the app

```bash
npx expo start -c
```

Scan the QR code with Expo Go. The `-c` flag clears the cache, which can be useful after adding routes.

If the app does not change after an edit, reload it (shake the phone and choose Reload, or press `r` in the terminal) before debugging.

## Building an installable Android app (EAS)

The app can be built in the cloud with EAS, allowing it to run without a laptop or Expo Go.

1. Install and log in:

   ```bash
   npm install -g eas-cli
   npx eas-cli login
   ```

2. The project is already linked (`app.json` holds the EAS project ID and Android package name), and `eas.json` has a `preview` profile that produces an installable `.apk`.

3. EAS builds on Expo's servers and cannot see your local `.env`, so configure the two public variables for the `preview` environment:

   ```bash
   npx eas-cli env:set --name EXPO_PUBLIC_SUPABASE_URL --value "https://your-project.supabase.co" --environment preview --visibility plaintext

   npx eas-cli env:set --name EXPO_PUBLIC_SUPABASE_ANON_KEY --value "your-publishable-key" --environment preview --visibility plaintext
   ```

4. Build:

   ```bash
   npx eas-cli build --platform android --profile preview
   ```

   On the first build, let EAS generate the Android keystore.

5. Open the download link on an Android phone and install the file.

Both variables are bundled into the app, so they are public by design. Never add the service-role key here.

## Project structure

```text
src/
  app/
    _layout.tsx        Root layout: fonts, session, route protection
    (auth)/            Log in and sign up screens
    (tabs)/            Chats inbox and profile screens
    new_chat.tsx       Search for a person and start a chat
    chat/[id].tsx      The conversation screen
  components/          Button, FormField, AuthLayout, Avatar,
                       MessageBubble, InboxRow
  lib/
    supabase.ts        Supabase client
    format_time.ts     Inbox timestamps and same-minute check

global.css             Tailwind theme tokens
eas.json               EAS build profiles

supabase/
  01_profiles.sql
  02_messaging.sql
  03_realtime_and_read.sql
  04_get_inbox.sql
  05_profile_grants.sql
  06_profile_constraints.sql
  tests/               SQL test scripts
```

## How it works

**Auth and routing**

The root layout reads the saved session and uses `Stack.Protected`: signed-out users can only reach the authentication screens, and signed-in users can only reach the app. Logging in or out redirects automatically, so individual screens do not need to handle redirects manually.

**Data model**

- `profiles`: one row per user (`id`, `username`, `display_name`, `bio`, `avatar_color`, `created_at`). A trigger creates it when an account is created.
- `conversations`: one row per pair of users. The pair is stored in a fixed order (`user_a < user_b`) with a unique constraint, so the same two people cannot have duplicate conversations. It also holds `last_message_at` and a short preview.
- `messages`: stores `conversation_id`, `sender_id`, `body`, `created_at` and a nullable `read_at` (`null` means unread).

**Real-time messaging**

Supabase Realtime publishes changes to `messages`, and row-level security still determines who can access each event.

The open chat subscribes to message changes for its conversation, while the inbox subscribes to message changes when it is on screen. Realtime does not replay events missed during disconnection, so both screens synchronize their data when subscriptions reconnect and when the app returns to the foreground.

Incoming messages are merged with existing messages by ID, preventing duplicates when a message arrives through both a live event and a database fetch. The inbox also groups bursts of events into a single refetch.

**Inbox**

`get_inbox()` returns every conversation for the signed-in user in one query: the other person's details, the latest message preview, its timestamp and the unread count.

It runs with the caller's own permissions, so row-level security applies. Conversations with no messages are hidden.

**Read state and Seen receipts**

`mark_conversation_read(conversation_id)` is the only way `read_at` is set. It identifies the caller from their session, refuses users who are not part of the conversation, and only updates messages the caller did not send.

The app calls it when a chat opens and when a message arrives while the chat is open, provided the app is in the foreground.

For outgoing messages, the latest saved message can display a `Seen` indicator once the other participant has read it. Realtime updates the existing message, while synchronization helps recover updates missed during interruptions.

**Sending and retrying messages**

Messages use IDs generated on the device. This allows a failed message to be retried using its original ID rather than creating a new message record.

The interface handles optimistic sending and keeps failed messages visible so the user can retry them. Duplicate-key recovery helps handle cases where a message was saved but its confirmation was lost.

**Pagination**

The chat initially loads the 50 newest messages. Older messages are fetched in pages as the user scrolls up.

Pagination uses keyset ordering based on `created_at` and `id`, which helps handle messages with matching timestamps. Existing messages are preserved while older pages are loaded.

**Profile editing**

Users can update their display name and bio. Usernames remain locked after registration.

Display names are trimmed and must contain between 1 and 40 characters. Bios are limited to 160 characters. Database permissions and constraints provide an additional layer of protection beyond the interface.

**Security (Row Level Security)**

- Only the two participants can read a conversation or its messages.
- A user can only send a message as themselves, inside their own conversations.
- Messages cannot be edited or deleted from the client.
- Clients can only supply `id`, `conversation_id`, `sender_id` and `body` when sending, so timestamps and `read_at` cannot be faked.
- Conversations are created only through the `get_or_create_conversation` function, which is safe against double taps and races.
- Functions that run with elevated rights (`mark_conversation_read`, `get_or_create_conversation`) take identity from the session, never from a user-supplied identity parameter.
- Profile update permissions restrict which columns a signed-in user can change.

**Design decisions worth knowing**

- Message IDs are generated on the device, so a failed send can be retried without creating a duplicate.
- The chat list is inverted (newest first), keeping the latest message at the bottom.
- A trigger keeps `last_message_at` and a short preview on each conversation for the inbox.
- A timestamp shows under the last bubble of each run of messages from the same sender within the same minute.

## Testing

Jibonge has SQL test scripts covering database permissions, conversation access, messaging rules, read receipts, inbox behaviour and profile constraints.

Run SQL tests manually in **Supabase Dashboard → SQL Editor**. Run each rollback-based script as one complete execution; do not run selected statements from the middle of a script.

**Available SQL test scripts**

- `supabase/tests/week2_tests.sql` — 9 checks on `mark_conversation_read`, including recipient-only access, preventing users from marking their own messages as read, rejecting strangers and signed-out users, and ensuring `read_at` is not overwritten.
- `supabase/tests/week2_inbox_tests.sql` — 7 checks on `get_inbox`, including conversation access, hidden empty chats, unread counts and newest-first ordering.
- `supabase/tests/week3_tests.sql` — 16 checks covering profile update permissions, profile constraints and conversation creation.
- `supabase/tests/messaging_tests.sql` — 41 checks covering conversation creation and access, messaging permissions, message validation, identity protection and message ordering.

**Test account requirements**

The Week 2 and Week 3 scripts use accounts named `owen_mwah`, `amara15` and `kimaniii` (the Week 3 tests use `owen_mwah` and `amara15`).

The messaging test script uses three dedicated accounts:

- `msg_test_a`
- `msg_test_b`
- `msg_test_c`

It checks that these accounts exist, have distinct user IDs and have no existing conversations before running. Test-created rows are contained in a transaction that ends with `ROLLBACK`, so they are not intended to remain in the database.

**Test results**

- Week 3 profile tests: 16 of 16 checks passed.
- Messaging test suite: 41 of 41 checks passed.

These results validate the database rules covered by those scripts. They do not replace testing the complete React Native experience, including two-account messaging, actual Realtime delivery, pagination and retry behaviour.

**Important:** `week2_inbox_tests.sql` resets message and conversation-preview data for its named test accounts before creating fixtures. Do not run it against accounts containing messages or other data you want to keep. Use disposable test accounts and inspect the script before running it.

## Demo

Demo accounts and a final build link will be added once final testing and deployment are complete.

## Known limitations

- Online presence is not implemented.
- The app currently focuses on text messaging; media and file sharing are out of scope.
- Push notifications are not implemented.
- Expo Go can lose its connection to the development server in airplane mode, so reconnection testing should account for the development environment.
- The app has been tested on Android through Expo Go. iOS has not yet been tested.
- The browser build has been used as a secondary test client, but final two-device end-to-end validation is still pending.
- End-to-end encryption is not implemented, and the app does not claim to provide it.
