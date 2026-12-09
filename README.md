# Jibonge

A mobile, one-to-one messaging app built with React Native, Expo and Supabase.

Jibonge is a small, complete messaging product: sign up, find a person, and chat with them one-to-one. Messages are stored in a database, delivered in real time and protected by row-level security. It is not trying to match WhatsApp feature for feature.

**Status:** the core messaging journey is built and has been tested by hand on two Android phones using the installed APK, and the 73 database checks pass. The Android build is installable (see [Try it](#try-it)). Known gaps are listed under [Known limitations](#known-limitations). The app is Android-first and has not been tested on iOS.

**What Jibonge is not:** it has no end-to-end encryption and does not claim any. Messages are stored as plain text in the database and are visible to whoever administers the Supabase project.

## Contents

- [Features](#features)
- [Tech stack](#tech-stack)
- [Try it](#try-it)
- [Run from source](#run-from-source)
- [Build the Android app (EAS)](#build-the-android-app-eas)
- [Project structure](#project-structure)
- [How it works](#how-it-works)
- [Testing](#testing)
- [Seed scripts](#seed-scripts)
- [Demo walkthrough](#demo-walkthrough)
- [Known limitations](#known-limitations)
- [Future work](#future-work)

## Features

- Sign up, log in and log out, with sessions that persist between launches.
- Unique usernames, with an availability check while signing up.
- Profile screen with display name, username, bio, email and join date. Display name and bio can be edited; the username is locked.
- Search for people by username or display name (part of a name matches), then open or create a one-to-one conversation. Duplicates are not possible.
- Send and receive text messages (emoji work). Messages are saved with timestamps and are there when you reopen the chat.
- Real-time delivery: a message appears on the other phone without refreshing.
- Inbox with the other person's name, a one-line preview, a timestamp and an unread badge. Unread rows are bold. The inbox updates live.
- Read and unread handling, and a **Seen** indicator on your latest sent message once the other person has opened the chat.
- Failed sends stay on screen with a tap-to-retry option. Retrying never creates a duplicate.
- Older messages load in pages of 50 as you scroll up.
- Loading, empty-inbox and network-error states, plus automatic catch-up when the connection returns or the app comes back to the foreground.
- Light theme only.

**Deliberately not built:** group chats, voice and video calls, stories, photo and file sharing, message editing and deletion, typing indicators, push notifications, online presence, and end-to-end encryption.

## Tech stack

| Area     | Tool                                                                                                                                                |
| -------- | --------------------------------------------------------------------------------------------------------------------------------------------------- |
| App      | React Native 0.86.3, React 19.2.3, Expo SDK 57 (`expo ~57.0.28`), Expo Router `~57.0.26` (typed routes)                                             |
| Styling  | NativeWind `5.0.0-rc.0` with Tailwind CSS 4.1.12 and `react-native-css` `3.1.0-rc.0` (both NativeWind packages are release candidates), Nunito font |
| Backend  | Supabase: Auth, Postgres, Row Level Security, Realtime (`@supabase/supabase-js ^2.118.0`)                                                           |
| Language | TypeScript `~6.0.3`                                                                                                                                 |
| Builds   | EAS Build (Android APK)                                                                                                                             |

## Try it

The easiest way to see Jibonge is to install the Android build and log in with the demo accounts.

- **Android app (APK):** https://github.com/Kimm-24/Jibonge/releases/download/week4-code-freeze/jibonge-1.0.0-a1a36dd.apk (all releases: https://github.com/Kimm-24/Jibonge/releases)
- **Built from:** commit `a1a36dd` (tag `week4-code-freeze`). Commits after that change only the README and the SQL test scripts, not the app.

### Install on Android

1. Open the link above in your phone's browser. The file downloads.
2. Your browser will probably warn "File might be harmful", because the app is not from the Play Store. Choose **Download anyway**.
3. Open the downloaded file. If Android says your browser is not allowed to install apps, allow it ("install unknown apps"); you can switch that off afterwards. Some phones run a security scan first, and if Google Play Protect warns about an unrecognised app, choose **Install anyway**.
4. When Android asks "Do you want to install this app?", tap **Install**, then **Open**.

The exact screens depend on your phone's make.

### Demo accounts

Log in with the **email** and password, not the username.

| Username     | Email                    | Password    |
| ------------ | ------------------------ | ----------- |
| `sam_demo`   | `sam_demo@example.com`   | `123mpaka8` |
| `amara_demo` | `amara_demo@example.com` | `123mpaka8` |

These accounts exist only for demonstration. They share one short conversation. Follow the [Demo walkthrough](#demo-walkthrough) to see real-time messaging between them.

The backend runs on a free Supabase project. If the app cannot sign in or load anything after a quiet period, the project may have paused: open the Supabase dashboard, find the project and choose **Resume project**.

## Run from source

### 1. Prerequisites

- Node.js and npm (a current LTS version; the version used during development is not pinned in the repo)
- A free Supabase project
- An Android phone or emulator. Expo Go was used during development, but the installed APK is the build that was tested for release.

### 2. Install

```bash
git clone https://github.com/Kimm-24/Jibonge.git
cd Jibonge
npm install
```

On Windows PowerShell, `npx` may be blocked by script policy. Use `npx.cmd` instead of `npx` (for example `npx.cmd expo start -c`). Git Bash does not have this problem.

### 3. Environment variables

Create a `.env` file in the project root (it is git-ignored; there is no `.env.example`). It needs two variables:

```env
EXPO_PUBLIC_SUPABASE_URL=https://your-project.supabase.co
EXPO_PUBLIC_SUPABASE_ANON_KEY=your-publishable-key
```

Use the publishable (anon) key only. Never put a secret or service-role key in the app, in EAS or in the repository.

### 4. Set up Supabase

1. In **Authentication → Providers**, make sure Email is enabled. Turn **Confirm email** off so new accounts can sign in straight away (this is how the demo project is set up).
2. Open **Supabase Dashboard → SQL Editor**.
3. Run these files from the `supabase/` folder, **in this order**, each as one complete execution:
   1. `01_profiles.sql`: the `profiles` table, its policies, the sign-up trigger and the username check.
   2. `02_messaging.sql`: `conversations` and `messages`, their policies and grants, the preview trigger and `get_or_create_conversation`.
   3. `03_realtime_and_read.sql`: adds `messages` to the Realtime publication and creates `mark_conversation_read`.
   4. `04_get_inbox.sql`: creates `get_inbox`.
   5. `05_profile_grants.sql`: limits which profile columns a signed-in user can update.
   6. `06_profile_constraints.sql`: field limits for profiles.

These are setup scripts, not tests. Run them once on a fresh project. Do not re-run the whole sequence on a database that already has data without reading what each script does first.

### 5. Run the app

```bash
npx expo start -c
```

Scan the QR code with Expo Go, or press `a` for an Android emulator. The `-c` flag clears the cache, which helps after adding routes. If the app does not seem to update after an edit, reload it (shake the phone and choose Reload, or press `r` in the terminal) before debugging.

Other checks: `npm run lint` and `npx tsc --noEmit`. The `reset-project` script in `package.json` is a leftover from the Expo template and does not work (the folder it points to does not exist); ignore it.

## Build the Android app (EAS)

The app is built in the cloud with EAS, so it runs without a laptop or Expo Go.

The project is linked to the author's Expo account. To build it under your own account, run `npx eas-cli init` and change the Android package name (`com.kimm.jibonge`) in `app.json` first.

1. Log in (no global install needed):

   ```bash
   npx eas-cli login
   ```

2. `eas.json` has three profiles: `development`, `preview` and `production`. The `preview` profile produces an installable `.apk` and uses the `preview` environment.

3. EAS builds on Expo's servers and cannot see your local `.env`, so add the two public variables to the `preview` environment:

   ```bash
   npx eas-cli env:set --name EXPO_PUBLIC_SUPABASE_URL --value "https://your-project.supabase.co" --environment preview --visibility plaintext
   npx eas-cli env:set --name EXPO_PUBLIC_SUPABASE_ANON_KEY --value "your-publishable-key" --environment preview --visibility plaintext
   ```

4. Build:

   ```bash
   npx eas-cli build --platform android --profile preview
   ```

   On the first build, let EAS generate the Android keystore. If it offers to also create an emulator build, answer `n`.

5. Open the download link on an Android phone and install the file.

Expo keeps build download links for 14 days on the free tier. That is why the APK in [Try it](#try-it) is also attached to a GitHub release, which does not expire.

Both variables are bundled into the app, so they are public by design. Never add the service-role key here.

## Project structure

```text
src/
  app/
    _layout.tsx          Root layout: fonts, session, route protection
    (auth)/              Log in and sign up screens
    (tabs)/              Chats inbox (index) and profile screens
    new_chat.tsx         Search for a person and start a chat
    chat/[id].tsx        The conversation screen
  components/            Avatar, AuthLayout, Button, FormField,
                         InboxRow, MessageBubble
  lib/
    supabase.ts          Supabase client
    format_time.ts       Inbox timestamps and same-minute check

assets/images/           App icon, splash and logo files
global.css               Tailwind theme tokens (colours, surfaces)
app.json                 Expo app configuration
eas.json                 EAS build profiles

supabase/
  01_profiles.sql ... 06_profile_constraints.sql   Database setup (run in order)
  seed/                  Admin scripts for pagination testing (see below)
  tests/                 SQL test scripts (see Testing)
```

## How it works

### Auth and routing

The root layout reads the saved session and uses Expo Router's `Stack.Protected`. Signed-out users can only reach the log-in and sign-up screens, and signed-in users can only reach the app. Logging in or out changes the session and the route guard redirects automatically, so individual screens never handle redirects themselves.

### Data model

- `profiles`: one row per user: `id` (the auth user id), `username` (3 to 20 characters: lowercase letters, digits and underscores; unique ignoring case), `display_name` (1 to 40 characters), `bio` (up to 160), `avatar_color` and `created_at`. A database trigger creates the row when an account is created. The `avatar_color` column exists but the app does not use it; avatar colours are derived from the user id.
- `conversations`: one row per pair of users, stored in a fixed order (`user_a < user_b`) with a unique constraint, so a pair can never have two conversations. It also holds `last_message_at` and a short preview of the latest message.
- `messages`: `id`, `conversation_id`, `sender_id`, `body` (not blank, at most 4,000 characters, also enforced in the app), `created_at` and a nullable `read_at` (`null` means unread). A trigger updates the conversation preview (first 80 characters, whitespace collapsed) when a newer message arrives.

### Real-time messaging

Supabase Realtime publishes changes to the `messages` table, and row-level security still decides who can receive each event. The open chat listens for its own conversation, and the inbox listens while it is on screen.

Realtime does not replay events missed while disconnected. Both screens therefore fetch fresh data when a subscription reconnects and when the app returns to the foreground. Incoming and fetched messages are merged by id, so a message that arrives both live and in a fetch is shown once, and a read timestamp is never moved backwards. The inbox groups bursts of events into one refetch.

### Inbox

`get_inbox()` returns every conversation for the signed-in user in one query: the other person's details, the latest preview, its timestamp and the unread count. It runs with the caller's own permissions, so row-level security applies. Conversations with no messages are hidden.

### Read state and Seen

`mark_conversation_read(conversation_id)` is the only way `read_at` is ever set. It takes the caller's identity from the session, refuses people who are not in the conversation, and only marks messages the caller did not send. The app calls it when a chat opens and when a message arrives while that chat is open, and only while the app is in the foreground. The sender then sees **Seen** on their newest saved message.

### Sending and retrying

Message ids are generated on the phone before sending. A new message appears immediately. If the send fails, the message stays on screen as a failed bubble you can tap to retry. The retry reuses the same id. If the first attempt actually reached the database and only the reply was lost, the database reports a duplicate-key error (`23505`); the app then checks that the row exists and treats the message as sent instead of creating a second one.

Failed and sending messages are held in memory only. They are not a durable outbox and are lost if the app is closed.

### Pagination

A chat opens with the newest 50 messages. Older messages load in pages of 50 as you scroll up, using a `(created_at, id)` keyset cursor so messages with identical timestamps are not skipped. The cursor keeps the exact timestamp string returned by the server, and local sending or failed messages are never used as a cursor.

### Profile editing

Display name (trimmed, 1 to 40 characters) and bio (up to 160) can be changed. The username cannot. Database permissions and constraints enforce the same limits, so they hold even if the app is bypassed.

### Security (Row Level Security)

- Only the two participants can read a conversation or its messages.
- A user can only send a message as themselves, inside their own conversations.
- Clients cannot edit or delete messages, and can only supply `id`, `conversation_id`, `sender_id` and `body` when sending. Timestamps and `read_at` cannot be faked.
- Conversations are created only through `get_or_create_conversation`, which is safe against double taps and races. Clients cannot insert into `conversations` directly.
- Functions that run with elevated rights (`get_or_create_conversation`, `mark_conversation_read`) take identity from the session and never from a parameter, and all functions set a fixed `search_path`.
- The Realtime publication contains only the `messages` table.
- Profile updates are limited to the user's own row and to display name, bio and avatar colour.

Things worth knowing, by design or by choice:

- Any signed-in user can read every profile (that is how search works).
- `is_username_available` can be called by signed-out users so sign-up can check a name, which means usernames can be probed.
- The `profiles` table keeps Supabase's default table grants. Row-level security is its only guard: there is no insert or delete policy, so those operations are refused. Removing the unused grants would add a second layer and is listed under future work.

### Design decisions

- Message ids come from the device, so a failed send can be retried without duplicates.
- The chat list is inverted so the newest message sits at the bottom.
- A timestamp appears under the last bubble of a run of messages from the same sender within the same minute.

## Testing

Jibonge has four SQL test scripts in `supabase/tests/`. Together they run 73 checks on the database rules: conversation access, messaging permissions and validation, read receipts, the inbox, and profile permissions and constraints. They are run by hand in **Supabase Dashboard → SQL Editor**. Each script runs inside a transaction that ends with `ROLLBACK`, so it leaves no data behind.

The app itself has no automated UI tests. Its behaviour was checked by hand: a full two-phone journey on the installed APK (sign up, search, send, real-time receive, inbox, unread and Seen, failed send and retry, pagination on a long chat, log out and back in) and a list of edge cases (very long messages, emoji, invalid input, interruptions, large fonts). These checks were run by the author and are not automated. The SQL scripts prove the database rules, not the screens.

### One-time setup: three test accounts

Run the setup scripts `01` to `06` first. Then create **three dedicated test accounts** by signing up in the app (or in Supabase Auth) with exactly these usernames:

- `msg_test_a`
- `msg_test_b`
- `msg_test_c`

Use any unused email addresses (for example `msg_test_a@example.com`) and any password. Confirm email must be off.

Two rules for these accounts:

- **Never chat with them.** Every script refuses to run if any test account it uses already has a conversation, and stops with a `SETUP FAIL` message. This guarantees the tests cannot touch real or demo data.
- **They are not the demo accounts.** Keep the demo accounts separate.

### Run order

Run each file as **one complete execution**. Do not select and run part of a script. The scripts do not depend on each other; this is the order used for the results below.

| Order | File                    | Checks | What the last result should show                                        |
| ----- | ----------------------- | ------ | ----------------------------------------------------------------------- |
| 1     | `messaging_tests.sql`   | 41     | One row: `total_tests` 41, `failed_tests` 0, `summary` ALL TESTS PASSED |
| 2     | `week2_tests.sql`       | 9      | `ALL 9 TESTS PASSED`                                                    |
| 3     | `week2_inbox_tests.sql` | 7      | `ALL 7 INBOX TESTS PASSED`                                              |
| 4     | `week3_tests.sql`       | 16     | `ALL 16 TESTS PASSED`                                                   |

What each file covers:

- `messaging_tests.sql`: conversation creation and access, messaging permissions, message validation, identity protection, message ordering and the conversation preview.
- `week2_tests.sql`: `mark_conversation_read`, including recipient-only access, refusing strangers and signed-out users, and never overwriting `read_at`.
- `week2_inbox_tests.sql`: `get_inbox`, including who can see which conversation, hidden empty chats, unread counts and newest-first ordering.
- `week3_tests.sql`: which profile fields can be edited, profile constraints, and rejecting signed-out and self-chat requests.

### If a test fails

- `week2_tests.sql`, `week2_inbox_tests.sql` and `week3_tests.sql` stop with an error that names the failed check (for example `T5 FAIL: ...`). The final "ALL ... PASSED" line only appears when every check passed.
- `messaging_tests.sql` finishes and reports `failed_tests` above 0 with the summary `FAIL`. Its per-check table lists failures first.
- If a script stops partway, run `ROLLBACK;` on its own before trying again.

### Check that nothing is left behind

Run this before and after a full test run. The two results must be identical:

```sql
select (select count(*) from public.profiles)      as profiles,
       (select count(*) from public.conversations) as conversations,
       (select count(*) from public.messages)      as messages;
```

### Check that a test can fail

To see the suite catch a real security regression, paste `messaging_tests.sql` into the SQL Editor as a scratch copy (do not save it) and add this line right after the first `do $$ ... $$;` block, before the tests:

```sql
grant delete on public.messages to authenticated;
```

Run it. Exactly one check fails ("Cannot delete a message") and the summary says `FAIL`. The extra grant is undone by the script's `ROLLBACK`. Confirm with:

```sql
select has_table_privilege('authenticated', 'public.messages', 'DELETE');
```

It must return `false`.

### Results

All 73 checks pass: 41 + 9 + 7 + 16.

## Seed scripts

`supabase/seed/` holds two admin scripts for testing pagination on a long conversation. They are run by hand in the SQL Editor, are not part of normal setup, and are not needed to use the app.

- `seed_long_chat.sql` adds 130 messages (bodies `Seed 001: ...` to `Seed 130: ...`) to one existing conversation, enough to span several pages of 50.
- `cleanup_long_chat.sql` deletes only messages whose body matches `^Seed [0-9]{3}: `, so it removes the seed messages and nothing else.

Both scripts were written for the author's own test accounts and name them directly. Read each script and change the usernames before running it on any other project, and never run it against a database whose real conversations you want to keep untouched without reading it first.

## Demo walkthrough

This follows two people, Sam and Amara, using Jibonge. You need two phones with the app installed, or one phone and a second person's phone. With only one phone you can log out and in between the two accounts, but you will not see messages arrive live.

1. On phone 1, log in as `sam_demo` (`sam_demo@example.com`). The inbox shows one conversation with Amara.
2. On phone 2, log in as `amara_demo` (`amara_demo@example.com`).
3. The shared chat already holds two starter messages: Sam asks whether Amara is free later, and Amara replies "Yeah, what's up? 😊". Open it on both phones.
4. Keep the chat open on phone 2. On phone 1, send a new message. It appears on phone 2 without any refresh.
5. On phone 1, your message now shows **Seen**, because phone 2 has the chat open. Reply from phone 2 and watch it arrive on phone 1.
6. Leave a chat and look at the inbox: the preview and time update, and a bold row with a badge means unread messages.
7. To see search, tap **+** on the Chats screen, type part of a username and open the chat.
8. Open the Profile tab to see the account details, edit the display name or bio, and log out.

Messages sent during a demo stay in the chat, because messages cannot be deleted from the app.

## Known limitations

- Failed and sending messages live only in memory and are lost if the app is closed. There is no durable outbox.
- There is no avatar colour picker. Colours are derived from the user id, and the `avatar_color` column is unused.
- There is no online presence or green dot, and no total unread badge on the Chats tab.
- The Chats screen has no search or filter. Search exists only on the New chat screen.
- Pagination of messages that share an identical timestamp exactly on a page boundary was designed for (keyset cursor) but not tested against a live database.
- Seven Expo SDK 57 packages are a patch version behind (`expo`, `expo-router`, `expo-constants`, `expo-linking`, `expo-splash-screen`, `expo-glass-effect`, `@expo/ui`). They were left as tested rather than upgraded late.
- NativeWind and `react-native-css` are release candidates.
- iOS has not been tested. The web build is only a secondary test client.
- Not built: push notifications, group chats, media and file sharing, message editing and deletion, typing indicators.
- No end-to-end encryption.
- Usernames can be probed and any signed-in user can read all profiles (see Security). The `profiles` table relies on row-level security alone, as described above.
- The backend runs on a free Supabase project that may pause after inactivity.
- Unused Expo template files remain in `assets/`.

## Future work

- Remove the unused default grants on `profiles` for a second security layer.
- A durable offline outbox for failed messages.
- Online presence, an unread total on the Chats tab and Chats search.
- Push notifications.
- Test pagination with identical timestamps at page boundaries.
- Upgrade the patch-behind Expo packages and re-test.
- Media sharing, message edit and delete, and group chats.

## License

MIT. See `LICENSE`.
