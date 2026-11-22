-- Signed-in users may edit only display_name, bio and avatar_color.
-- username, id and created_at can no longer be changed from the app.
-- The existing RLS policy still limits updates to your own row.
revoke update on public.profiles from public, anon, authenticated;
grant update (display_name, bio, avatar_color) on public.profiles to authenticated;
