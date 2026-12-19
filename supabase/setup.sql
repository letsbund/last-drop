-- LAST DROP account schema
-- Run this once in the Supabase SQL Editor for your project.

create table if not exists public.profiles (
  id uuid primary key references auth.users(id) on delete cascade,
  display_name text not null,
  matches_played integer not null default 0 check (matches_played >= 0),
  wins integer not null default 0 check (wins >= 0),
  eliminations integer not null default 0 check (eliminations >= 0),
  current_win_streak integer not null default 0 check (current_win_streak >= 0),
  best_win_streak integer not null default 0 check (best_win_streak >= 0),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create unique index if not exists profiles_display_name_ci
  on public.profiles (lower(display_name));

alter table public.profiles enable row level security;

drop policy if exists "Players can read their own profile" on public.profiles;
create policy "Players can read their own profile"
  on public.profiles
  for select
  to authenticated
  using ((select auth.uid()) = id);

revoke all on public.profiles from anon, authenticated;
grant select on public.profiles to authenticated;

-- Create a profile automatically after Supabase Auth creates a user.
create or replace function public.handle_new_last_drop_user()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  requested_name text;
  final_name text;
begin
  requested_name := coalesce(
    nullif(trim(new.raw_user_meta_data ->> 'display_name'), ''),
    split_part(coalesce(new.email, 'Spieler'), '@', 1),
    'Spieler'
  );
  requested_name := left(regexp_replace(requested_name, '[^a-zA-Z0-9 _-]', '', 'g'), 16);
  if length(requested_name) < 3 then
    requested_name := 'Spieler';
  end if;

  final_name := requested_name;
  if exists (select 1 from public.profiles p where lower(p.display_name) = lower(final_name)) then
    final_name := left(requested_name, 7) || '_' || substr(replace(new.id::text, '-', ''), 1, 8);
  end if;

  insert into public.profiles (id, display_name)
  values (new.id, final_name)
  on conflict (id) do nothing;

  return new;
end;
$$;

drop trigger if exists on_auth_user_created_last_drop on auth.users;
create trigger on_auth_user_created_last_drop
  after insert on auth.users
  for each row execute procedure public.handle_new_last_drop_user();

-- The browser cannot directly update profile rows. These authenticated RPCs
-- enforce ownership and update only the fields they are designed to change.
create or replace function public.record_match_result(
  p_won boolean,
  p_eliminations integer
)
returns jsonb
language plpgsql
security definer
set search_path = public, auth
as $$
declare
  player_id uuid := auth.uid();
  updated_profile public.profiles;
begin
  if player_id is null then
    raise exception 'Authentication required';
  end if;

  if p_won is null or p_eliminations is null or p_eliminations < 0 or p_eliminations > 50 then
    raise exception 'Invalid match result';
  end if;

  update public.profiles
  set
    matches_played = matches_played + 1,
    wins = wins + case when p_won then 1 else 0 end,
    eliminations = eliminations + p_eliminations,
    current_win_streak = case when p_won then current_win_streak + 1 else 0 end,
    best_win_streak = case
      when p_won then greatest(best_win_streak, current_win_streak + 1)
      else best_win_streak
    end,
    updated_at = now()
  where id = player_id
  returning * into updated_profile;

  if not found then
    raise exception 'Player profile not found';
  end if;

  return to_jsonb(updated_profile);
end;
$$;

create or replace function public.update_profile_name(p_display_name text)
returns jsonb
language plpgsql
security definer
set search_path = public, auth
as $$
declare
  player_id uuid := auth.uid();
  cleaned_name text := trim(coalesce(p_display_name, ''));
  updated_profile public.profiles;
begin
  if player_id is null then
    raise exception 'Authentication required';
  end if;

  if length(cleaned_name) < 3 or length(cleaned_name) > 16
     or cleaned_name !~ '^[a-zA-Z0-9 _-]+$' then
    raise exception 'Name must be 3-16 characters (letters, numbers, spaces, _ or -)';
  end if;

  if exists (
    select 1 from public.profiles p
    where lower(p.display_name) = lower(cleaned_name)
      and p.id <> player_id
  ) then
    raise exception 'This player name is already taken';
  end if;

  update public.profiles
  set display_name = cleaned_name, updated_at = now()
  where id = player_id
  returning * into updated_profile;

  if not found then
    raise exception 'Player profile not found';
  end if;

  return to_jsonb(updated_profile);
end;
$$;

revoke all on function public.handle_new_last_drop_user() from public, anon, authenticated;
revoke all on function public.record_match_result(boolean, integer) from public, anon;
revoke all on function public.update_profile_name(text) from public, anon;
grant execute on function public.record_match_result(boolean, integer) to authenticated;
grant execute on function public.update_profile_name(text) to authenticated;
