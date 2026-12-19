# LAST DROP account system — setup notes

The account implementation is staged on the `account-system` branch. It is not merged into the currently published GitHub Pages game.

## Why the hosting must change

GitHub says Pages should not be used for sensitive transactions such as sending passwords. Do not enable the registration form on the current `github.io` production URL. Use Cloudflare Pages (or another suitable application host) first.

Cloudflare Pages can connect directly to this GitHub repository and automatically deploy commits. For this plain HTML project, use the repository root as the output directory and no framework preset.

## Supabase setup

1. Create a Supabase project.
2. Open the Supabase SQL Editor and run all of `supabase/setup.sql`.
3. In Supabase Authentication → URL Configuration, set Site URL to `https://last-drop-4ds.pages.dev/`. Add `https://last-drop-4ds.pages.dev/` to Redirect URLs. The confirmation and password-reset links return to this page. The email template should retain the standard `{{ .ConfirmationURL }}` link (or use `{{ .RedirectTo }}` when building a custom link).
4. In Project Settings / API, copy the Project URL and the **publishable** key.
5. Put those two values in `supabase-config.js`:
   - `url`: Project URL
   - `publishableKey`: publishable key

Only a publishable key belongs in frontend code. Never paste a `sb_secret_...` or `service_role` key into the repository or chat.

## Hosting handoff

In Cloudflare Pages, connect the GitHub repository `letsbund/last-drop`, select branch `account-system`, and deploy the repository root as a static HTML site. Once the new host and Supabase project are connected, the account flow can be tested end to end.

## Current account features

- Email/password sign-up and sign-in
- Email confirmation flow and password reset
- Player display name
- Personal match, win, elimination, current-win-streak and best-win-streak stats
- Match results are submitted only for Battle Royale; training does not affect the account stats
- Profile rows are protected by Row Level Security and browser access is limited to the signed-in user's own profile
- Public Top 20 leaderboard reads only display names and aggregated match statistics via `get_leaderboard`; run `supabase/leaderboard.sql` after `supabase/setup.sql`

## Leaderboard setup

After `supabase/setup.sql` has run, execute all of `supabase/leaderboard.sql` in the Supabase SQL Editor. It creates the public read-only Top 20 RPC used by the in-game leaderboard. It returns display names, wins, eliminations, matches, win rate and best win streak; it does not return email addresses or auth user IDs.

## Important gameplay limitation

The game simulation still runs in the browser. Account data is stored securely per user, but match results are currently client-reported. This is not a cheat-proof competitive ranking system. A future public leaderboard or tournament mode needs server-authoritative match validation.
