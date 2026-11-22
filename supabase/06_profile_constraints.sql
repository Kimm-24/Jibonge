-- Re-runnable: drops the constraints first, then adds them inside one transaction.
begin;

alter table public.profiles
  drop constraint if exists display_name_length,
  drop constraint if exists bio_length,
  drop constraint if exists avatar_color_allowed;

alter table public.profiles
  add constraint display_name_length
    check (display_name is null
           or (char_length(display_name) <= 40 and char_length(btrim(display_name)) >= 1)),
  add constraint bio_length
    check (bio is null or char_length(bio) <= 160),
  add constraint avatar_color_allowed
    check (avatar_color is null
           or avatar_color in ('coral', 'peach', 'butter', 'mint', 'lavender'));

commit;
