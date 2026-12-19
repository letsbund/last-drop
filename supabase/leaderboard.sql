-- LAST DROP public Top 20 leaderboard
-- Run once in Supabase SQL Editor after setup.sql.
-- Exposes player display names and public game statistics only. No emails or auth user IDs.

create or replace function public.get_leaderboard(p_limit integer default 20)
returns table (
  place bigint,
  display_name text,
  wins integer,
  eliminations integer,
  matches_played integer,
  win_rate numeric,
  best_win_streak integer
)
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
  return query
  select
    row_number() over (
      order by
        p.wins desc,
        p.eliminations desc,
        (p.wins::numeric / nullif(p.matches_played, 0)) desc,
        p.best_win_streak desc,
        lower(p.display_name) asc
    )::bigint as place,
    p.display_name,
    p.wins,
    p.eliminations,
    p.matches_played,
    round((p.wins::numeric * 100) / nullif(p.matches_played, 0), 1) as win_rate,
    p.best_win_streak
  from public.profiles as p
  where p.matches_played > 0
  order by
    p.wins desc,
    p.eliminations desc,
    (p.wins::numeric / nullif(p.matches_played, 0)) desc,
    p.best_win_streak desc,
    lower(p.display_name) asc
  limit greatest(1, least(coalesce(p_limit, 20), 20));
end;
$$;

-- The function is intentionally public: it returns only public ranking data.
-- It is read-only and has no parameters that can widen access beyond the top 20.
revoke all on function public.get_leaderboard(integer) from public;
revoke all on function public.get_leaderboard(integer) from anon, authenticated;
grant execute on function public.get_leaderboard(integer) to anon, authenticated;
