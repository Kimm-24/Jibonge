This is an Expo/React Native mobile application. Prioritize mobile-first patterns, performance, and cross-platform compatibility.

## Expo has changed — do not trust your training data

Expo ships breaking changes every SDK release. APIs you remember are likely renamed, moved, or removed. Before writing any code that touches an Expo, EAS, or React Native API:

1. Read the major version of the `expo` package in `package.json`.
2. Fetch the matching versioned docs: `https://docs.expo.dev/versions/v<major>.0.0/`
3. For anything else, fetch https://docs.expo.dev/llms.txt — an index of all Expo docs with corrections to common LLM misconceptions. Follow its links to the specific page you need; never answer from memory.

## Commands

Use `bunx` instead of `npx` if the project uses bun (`bun.lock` present).

```bash
npx expo install <package>  # ALWAYS use instead of npm/yarn/pnpm/bun add — resolves SDK-compatible versions
npx expo start              # start the dev server
npx expo lint               # lint
npx tsc --noEmit            # typecheck
npx expo-doctor             # diagnose dependency and config issues
npx expo install --fix      # fix incompatible package versions
```

Run lint and typecheck before declaring any task done.

In Windows PowerShell, `npx.ps1` is blocked by the script policy. Use `npx.cmd` there (for example `npx.cmd tsc --noEmit`).

## Navigation & Routing

- Use **Expo Router** for all navigation. Routes live in `src/app/` — every file there is a screen, `_layout.tsx` files define navigators. Keep non-route code (components, hooks, utils) outside `src/app/`.
- Import `Link`, `router`, and `useLocalSearchParams` from `expo-router`.
- Docs: https://docs.expo.dev/router/introduction.md

## Building with EAS

Use EAS to build, sign, and submit the app in the cloud (`eas build`, `eas submit`) and to ship over-the-air updates (`eas update`) — no local Xcode or Android Studio required. Run EAS CLI as `bunx eas-cli <command>` in Bun projects, or `npx eas-cli@latest <command>` otherwise; substitute that for bare `eas` in docs examples.
Docs: https://docs.expo.dev/eas/index.md

## Rules

- If `ios/` and `android/` directories do not exist, they are generated (Continuous Native Generation). Never create or edit them by hand — configure native behavior in `app.json` and config plugins.
- Expo Go only includes its bundled native modules. After adding a library with native code, the app needs a development build: `npx expo run:ios|android` locally, or `eas build --profile development`.
- Prefer recommended Expo modules over third-party libraries, and check your available skills before adding dependencies. Docs: https://docs.expo.dev/versions/latest/index.md

## Jibonge: project context

Jibonge is a mobile-only, one-to-one messaging app: React Native + Expo Router (typed routes), NativeWind on Tailwind v4, TypeScript, Supabase (Auth, Postgres, RLS, Realtime). It is a small MVP whose goal is a coherent app that works end to end. It is now in its final week (Week 4: prove, polish, hand over).

Not building: group chats, calls, media, message edit/delete, typing indicators, push notifications, presence/online dot, avatar colour swatches (cut). End-to-end encryption is not implemented. Never claim it in code, copy or docs.

## Jibonge: how to work with me

- Explain a change before making it. Show complete files, not fragments.
- One step at a time. For every command or test, say what output to expect.
- Do not guess about files you haven't read. Read the real file first.
- SQL: write it to a file under `supabase/` and stop. Never run SQL, never use database credentials, never touch the service-role key. I review SQL and run it myself in the Supabase SQL editor.
- Protect the core: send, store, real-time receive, inbox, read/unread, error states. Cut optional features first.
- Ask before adding a dependency. Do not set up EAS Update (over-the-air updates are not planned). The Android APK is rebuilt at milestones with `npx eas-cli build --platform android --profile preview`.
- No unrelated changes. If you notice something else worth fixing, say so and leave it.
- Do not change layouts, colours or tokens unless I ask. The design comes from Figma.
- If a skill conflicts with these rules, these rules win.

## Jibonge: code conventions

- Arrow-function components, snake_case file names, `className` styling, `@/` alias for `src/`.
- `useSafeAreaInsets`, not SafeAreaView. Use the shared `Button` and `FormField`.
- Use theme tokens from `global.css` (`@theme`), not raw hex. For props that can't take classes: primary #d2432e, ink #3b2a25, ink-muted #836863, error #c8372d, line #ebdccd.
- No manual auth redirects: the root layout uses `Stack.Protected`. A new signed-in screen must be registered inside the `session` guard.
- Typed routes: navigate with `{ pathname: "/chat/[id]", params: { id } }`. After adding routes, restart with `npx expo start -c`.
- NativeWind: keep `active:` classes always present on a Pressable, and toggle only other classes.
- Windows: use `npx eas-cli` (no global `eas`). Quote paths with brackets or parentheses in git, for example `"src/app/chat/[id].tsx"`.

## Jibonge: database facts

- Tables: `profiles`, `conversations` (canonical pair order `user_a < user_b`), `messages` (`read_at` null means unread).
- Clients cannot set `created_at` or `read_at`, cannot create conversations directly, and cannot edit or delete messages. They use `get_or_create_conversation`, `mark_conversation_read` and `get_inbox`.
- Profile updates are limited to `display_name`, `bio` and `avatar_color`. Never send `username`, `id` or `created_at`. `avatar_color` is NOT NULL with default `coral`. `display_name` is 1 to 40 characters and not blank. `bio` is at most 160 characters.
- Avatar colour: every avatar is coloured from a hash of the user's id in `src/components/avatar.tsx` (shared `Avatar`, `seed` = the user's id), including the own-profile screen. The `avatar_color` column is NOT used by the app: every profile holds the default `coral` and the colour picker was cut. Do not wire `avatar_color` into any UI. An earlier attempt to do so would have made every avatar the same colour.
- Realtime is enabled on `messages` only.
- SQL tests use ONLY the dedicated accounts `msg_test_a`, `msg_test_b` and `msg_test_c`, which must have no conversations. Never use personal or demo accounts in tests. The test files are in `supabase/tests/` and each ends in ROLLBACK.
- Env vars: `EXPO_PUBLIC_SUPABASE_URL`, `EXPO_PUBLIC_SUPABASE_ANON_KEY`. The service-role key must never be in the app, EAS or the repo.

## Jibonge: chat rules that must not break

- Message ids are generated on the client and reused on retry. Error `23505` means an earlier attempt saved, so verify the row and treat it as sent.
- Every message list merges through `mergeMessages`: de-duplicated by id, server rows win, `read_at` never goes backwards, and local sending or failed rows are kept.
- The pagination cursor is `(created_at, id)`, uses the exact timestamp string from the server, and comes from saved messages only.
- Realtime UPDATE events (read receipts) only change rows already on screen. They never add rows.
- Every Realtime subscription uses a unique channel name.
- Failed messages live in memory only.

## Week 4 rules (final week: prove, polish, hand over)

Scope

- No new features. Fix bugs, polish, test, document. New ideas go in the README's "future work".
- Protect the core: send, store, real-time receive, inbox, read/unread, error states. Rerun the core journey after any fix.
- No new dependencies. No schema changes without my approval. No refactors.
- Code freezes at the end of Day 4. After that: docs, demo data and the final build only.

Process

- Investigate first. Report root cause and a plan. Do not edit until I approve in chat; a default form option is not approval.
- Every plan states: what the user will SEE after the change, which data it depends on (query it, don't assume), and which files it touches.
- Before calling a task done: run `npx.cmd tsc --noEmit`, `npx.cmd expo lint` and `git diff --check`, and paste the output. Types and lint don't prove the behaviour is right, so give me a manual test plan with the expected result of each step.
- One change per commit. Do not commit or push unless I ask.

Secrets

- Never open, print, quote or commit .env or any key. Variable names only.
