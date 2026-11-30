# Jibonge

A mobile-first, one-to-one messaging app built with React Native, Expo, TypeScript and Supabase.

Jibonge lets people create an account, find another user and have a private one-to-one text conversation. Messages are stored in Supabase Postgres, delivered in real time and protected by row-level security (RLS).

The goal is a small, coherent messaging product—not a WhatsApp clone.

**Project status:** The core messaging experience is implemented, including authentication, the live inbox, real-time messaging, read/unread state, failed-send retry, older-message pagination, Seen receipts and profile editing. Final device testing, backend test execution and demo preparation should be completed before calling the MVP release-ready.

## Features

### Implemented

- Sign up, log in and log out, with sessions persisted between launches
- Unique usernames, with an availability check during sign up
- Profile viewing and editing (display name and bio); username is read-only
- Search for people by name or username, excluding the signed-in user
- Start or reopen a one-to-one conversation without creating duplicates
- Send and receive text messages with timestamps
- Real-time message delivery without refreshing
- Catch-up sync when the app returns to the foreground or a Realtime subscription reconnects
- Inbox with the other person's details, latest-message preview, timestamp and unread count
- Live inbox updates when messages arrive
- Read/unread state: opening a conversation marks the other person's messages as read while the app is in the foreground
- Seen receipt on the newest saved message sent by you, once the recipient has read it
- Optimistic message sending, with sending and failed states
- Tap a failed message to retry sending it; the same message ID is reused to prevent duplicate messages
- Load older messages in pages of 50, using a stable (created_at, id) cursor
- Loading, empty, error and retry states in the main messaging screens
- Android APK builds configured through EAS

### Remaining / not part of the core MVP

- Final end-to-end testing on physical devices and across two user accounts
- Run and record the current Supabase SQL test scripts against a dedicated test setup
- Prepare demo accounts and publish a current APK download link
- Online presence and a total unread badge on the Chats tab are optional stretch features, not core requirements

### Deliberately out of scope

- Group chats
- Voice or video calls
- Photos, videos and file sharing
- Stories
- Message editing and deletion
- Typing indicators
- Push notifications
- End-to-end encryption (it is **not** implemented, and Jibonge does not claim to provide it)

## Tech stack

| Area | Tool |
| --- | --- |
| App | React Native, Expo, Expo Router (typed routes) |
| Language | TypeScript |
| Styling | NativeWind (Tailwind CSS v4), Nunito |
| Backend | Supabase Auth, Postgres, Row Level Security and Realtime |
| Builds | EAS Build (Android APK) |

## Getting started

### 1. Prerequisites

- Node.js and npm
- A Supabase project
- A phone with Expo Go, or an emulator

### 2. Install

```bash
git clone https://github.com/Kimm-24/Jibonge.git
cd Jibonge
npm install
```

### 3. Environment variables

Create a .env file in the project root (it is git-ignored) with your Supabase project URL and publishable key:

```env
EXPO_PUBLIC_SUPABASE_URL=https://your-project.supabase.co
EXPO_PUBLIC_SUPABASE_ANON_KEY=your-publishable-key
```

Use the Supabase publishable (anon) key only. Never put a secret or service-role key in the app, EAS environment or repository.

### 4. Set up Supabase

In **Authentication → Providers**, enable Email. For local development, email confirmation can be disabled in the Supabase dashboard if you want to sign in immediately after registration.

Run the SQL files in this order in the Supabase SQL editor:

1. `supabase/01_profiles.sql` — creates the profiles table, profile policies and sign-up trigger.
2. `supabase/tests/02_messaging.sql` — creates the conversations and messages tables, RLS policies, grants, last-message trigger and get_or_create_conversation function. Despite its location under tests/, this is the messaging schema setup script; run it once during database setup.
3. `supabase/03_realtime_and_read.sql` — enables Realtime for messages and creates mark_conversation_read.
4. `supabase/04_get_inbox.sql` — creates the get_inbox function used by the Chats screen.
5. `supabase/05_profile_grants.sql` — restricts profile updates to the permitted columns.
6. `supabase/06_profile_constraints.sql` — adds profile field and avatar-colour constraints.

Review each SQL file before running it. The scripts in supabase/tests/ that are labelled as tests are separate from the schema setup script above.

### 5. Run the app

```bash
npx expo start -c
```

Scan the QR code with Expo Go. The -c flag clears the Metro cache, which can help after adding or changing routes.

If the app does not appear to update after an edit, reload it before investigating further (shake the phone and choose Reload, or press r in the terminal).

## Building an installable Android app (EAS)

The project is configured for cloud Android builds through EAS.

1. Install and log in to EAS CLI:

   ```bash
   npm install -g eas-cli
   npx eas-cli login
   ```

2. The Expo project is linked in app.json, and eas.json contains a preview profile configured to produce an installable APK.
3. EAS cloud builds do not automatically use your local .env file. Add the two public Supabase variables to the EAS preview environment:

   ```bash
   npx eas-cli env:set --name EXPO_PUBLIC_SUPABASE_URL --value "https://your-project.supabase.co" --environment preview --visibility plaintext
   npx eas-cli env:set --name EXPO_PUBLIC_SUPABASE_ANON_KEY --value "your-publishable-key" --environment preview --visibility plaintext
   ```

4. Build the APK:

   ```bash
   npx eas-cli build --platform android --profile preview
   ```

5. Open the EAS build link on an Android phone and install the APK.

These two environment variables are bundled into the client app and are public by design. Never add the Supabase service-role key.

## Project structure

```
src/
  app/
    _layout.tsx          Root layout: fonts, session and route protection
    (auth)/              Log in and sign up screens
    (tabs)/              Chats inbox and profile screens
    new_chat.tsx         Search for a person and start a conversation
    chat/[id].tsx        Conversation screen
  components/            Shared UI: Button, FormField, Avatar,
                         MessageBubble and InboxRow
  lib/
    supabase.ts          Supabase client
    format_time.ts       Inbox timestamps and same-minute helper
global.css               Tailwind theme tokens
app.json                 Expo app configuration
eas.json                 EAS build profiles
supabase/
  01_profiles.sql
  03_realtime_and_read.sql
  04_get_inbox.sql
  05_profile_grants.sql
  06_profile_constraints.sql
  tests/
    02_messaging.sql     Messaging schema setup (run once)
    messaging_tests.sql  Earlier messaging/RLS test script
    week2_tests.sql
    week2_inbox_tests.sql
    week3_tests.sql
```

## How it works

### Authentication and routing

The root layout reads the saved Supabase session and uses Expo Router's Stack.Protected to separate signed-out and signed-in routes. Logging in or out changes the session, and the route guard handles access.

### Data model

- profiles: one row per user, including id, username, display_name, bio, avatar_color and created_at. A database trigger creates the profile when an account is created.
- conversations: one row per pair of users. The pair is stored in canonical order (user_a < user_b) and protected by a unique constraint, preventing duplicate conversations. It also stores the latest message time and preview.
- messages: stores conversation_id, sender_id, body, created_at and nullable read_at. A null read_at means the message has not been marked as read.

### Real-time messaging

Supabase Realtime publishes message changes. The open chat subscribes to changes for its conversation, while the inbox listens for message changes and refreshes its data.

Realtime does not replay events missed while disconnected. The app therefore fetches recent data again when a subscription reconnects and when the app returns to the foreground. Incoming and fetched chat rows are merged by message ID to avoid duplicates.

### Sending and retrying

Messages appear optimistically before the database request finishes. A failed message remains visible with a retry action. The client generates the message ID before sending and reuses that same ID when retrying. If the first request reached the database but its response was lost, the client checks for the existing row rather than creating a duplicate.

Failed/sending state is held locally in memory; it is not a durable offline outbox.

### Pagination

The chat initially loads the newest 50 saved messages. Older messages are fetched in pages of 50 using a (created_at, id) cursor. The exact timestamp string returned by the server is retained for the cursor so messages sharing a timestamp are not skipped. Local sending/failed messages are not used as pagination cursors.

### Read state and Seen

The mark_conversation_read(conversation_id) database function identifies the caller from their session and only marks messages sent by the other participant. The app calls it when a conversation opens and when a new incoming message arrives while that conversation is visible and the app is active.

For the sender, the chat displays **Seen** on their newest saved message once its read_at value is set. Sending and failed messages are not treated as read receipts.

### Inbox

The get_inbox() function returns the signed-in user's conversations, the other participant's details, latest-message preview, timestamp and unread count. The inbox refreshes on Realtime events and when the app returns to the foreground.

### Security (Row Level Security)

- Only conversation participants can read that conversation and its messages.
- A user can only send messages as themselves and inside conversations they belong to.
- Clients cannot edit or delete messages.
- Clients cannot supply message created_at or read_at values when inserting messages.
- Conversations are created through get_or_create_conversation, not direct client inserts.
- Profile updates are restricted to the user's own permitted profile fields.
- Elevated database functions derive the caller's identity from the authenticated session, not a user ID supplied by the client.
- The Supabase service-role key must never be included in the mobile app.

## Testing

SQL test scripts are available under supabase/tests/. Run them in the Supabase SQL editor using dedicated test accounts, and check the final result printed by each script. The scripts that begin a transaction and finish with ROLLBACK are designed to undo their test data changes.

- week2_tests.sql: 9 checks for mark_conversation_read, including participant access, signed-out access, unread counts and preserving existing read timestamps. Expected final result: ALL 9 TESTS PASSED.
- week2_inbox_tests.sql: 7 checks for get_inbox, including participant visibility, unread counts, ordering and signed-out access. Expected final result: ALL 7 INBOX TESTS PASSED.
- week3_tests.sql: 16 checks covering profile update permissions and constraints, sign-up trigger configuration, and conversation creation. Expected final result: ALL 16 TESTS PASSED.
- messaging_tests.sql: an earlier messaging/RLS test script. It contains hard-coded test user IDs and destructive setup for conversations between those users. Review and adapt it carefully; do not run it against real user conversations.

The current test scripts expect accounts with usernames owen_mwah, amara15 and kimaniii where specified. Check the setup section of each script and change the usernames only if your dedicated test accounts differ.

The presence of test scripts in the repository does not by itself mean they have been run successfully against the current Supabase project. Record the actual results when validating a release.

## Known limitations

- Failed and sending messages are stored in local component state, not a persistent offline queue. They may not survive closing or restarting the app.
- Online presence is not implemented.
- There is no total unread badge on the Chats tab.
- Push notifications are not implemented.
- Media and file sharing, group chats, calls, stories, typing indicators, and message editing/deletion are outside the project scope.
- End-to-end encryption is not implemented.
- iOS and real-world multi-device behaviour should be tested before describing the app as fully validated across platforms.
- Expo Go's connection to the development server is not a reliable way to test airplane-mode behaviour; use a suitable standalone or development build for offline/reconnection testing.

## Demo

Demo accounts and a current APK download link will be added after the final validation pass.
