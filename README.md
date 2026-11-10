# Jibonge

A mobile, one-to-one messaging app built with React Native, Expo and Supabase.

Jibonge is a small, complete messaging product: sign up, find a person, and chat with them one-to-one, with messages stored in a database and protected by row-level security. It is not trying to match WhatsApp feature for feature.

**Status:** Week 1 complete. Accounts, profiles, user search, and one-to-one messaging with persistent history all work. Real-time delivery, the inbox list and read receipts are next.

## Features

**Working now**

- Sign up, log in and log out, with the session kept between launches
- Unique usernames, with an availability check on sign up
- Profile screen (name, @username, bio, email, join date)
- Search for people by name or username (partial match, excludes yourself)
- Start or reopen a one-to-one conversation (never creates duplicates)
- Send and read text messages with timestamps, saved to the database
- Optimistic sending, with loading, empty and error states

**Planned**

- Real-time delivery without refreshing
- Inbox with latest-message previews, timestamps and unread counts
- Read / unread state and "Seen"
- Failed-send retry, pagination of older messages, profile editing
- Backend tests, EAS build and demo accounts

**Deliberately out of scope:** group chats, voice and video calls, stories, media and file sharing, message editing and deletion, typing indicators, push notifications. End-to-end encryption is **not** implemented, and the app does not claim it.

## Tech stack

| Area     | Tool                                                             |
| -------- | ---------------------------------------------------------------- |
| App      | React Native, Expo, Expo Router (typed routes)                   |
| Styling  | NativeWind (Tailwind CSS v4), Nunito font                        |
| Backend  | Supabase: Auth, Postgres, Row Level Security, Realtime (planned) |
| Language | TypeScript                                                       |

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
2. In the SQL editor, run the files in `supabase/` in this order:
   1. `01_profiles.sql` creates the `profiles` table, its policies, the signup trigger and the username check
   2. `02_messaging.sql` creates `conversations` and `messages`, their policies, grants, trigger and the create-or-get function

### 5. Run

```bash
npx expo start -c
```

Scan the QR code with Expo Go. The `-c` flag clears the cache, which matters after adding routes.

## Project structure

```
src/
  app/
    _layout.tsx        Root layout: fonts, session, route protection
    (auth)/            log_in, sign_up
    (tabs)/            index (Chats), profile
    new_chat.tsx       Search for a person and start a chat
    chat/[id].tsx      The conversation screen
  components/          Button, FormField, AuthLayout, Avatar, MessageBubble
  lib/supabase.ts      Supabase client
global.css             Tailwind theme tokens (colors, type scale, radii)
supabase/              SQL for the database
```

## How it works

**Auth and routing.** The root layout reads the saved session and uses `Stack.Protected`: signed-out users can only reach the auth screens, and signed-in users can only reach the app. Logging in or out redirects automatically, so no screen redirects by hand.

**Data model.**

- `profiles`: one row per user (`id`, `username`, `display_name`, `bio`, `avatar_color`, `created_at`). A trigger creates it when an account is created.
- `conversations`: one row per pair of users. The pair is stored in a fixed order (`user_a < user_b`) with a unique constraint, so the same two people can never have two conversations.
- `messages`: `conversation_id`, `sender_id`, `body`, `created_at` and a nullable `read_at` (null means unread).

**Security (Row Level Security).**

- Only the two participants can read a conversation or its messages.
- You can only send a message as yourself, inside your own conversations.
- Messages cannot be edited or deleted from the client.
- Clients can only supply `id`, `conversation_id`, `sender_id` and `body` when sending, so timestamps and `read_at` cannot be faked.
- Conversations are created only through the `get_or_create_conversation` function, which is safe against double taps and races.

**Design decisions worth knowing.**

- Message ids are generated on the device, so a failed send can be retried without creating a duplicate.
- The chat list is inverted (newest first), which keeps the latest message at the bottom and prepares for loading older messages in pages.
- A trigger keeps `last_message_at` and a short preview on each conversation for the inbox.

## Testing

`supabase/tests/messaging_tests.sql` runs 41 checks in the Supabase SQL editor. It impersonates two users and a stranger and tries to break each rule: reading other people's chats, spoofing a sender, editing or deleting messages, faking timestamps, invalid message bodies, duplicate conversations and the trigger's ordering. Every row should say PASS.

The script has the test users' ids written into it and deletes any conversation between them, so update the ids to your own test accounts and do not run it against real conversations.

## Demo

Demo accounts and a build link will be added in the final week.

## Known limitations

- New messages appear when you reopen a chat; real-time delivery is not built yet.
- A message that saves but whose confirmation is lost can be sent twice on retry. Retry handling is planned.
- Tested on Android through Expo Go; iOS has not been tested.
