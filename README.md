# KwaDyani

**Our Home, In Sync.** A private household space for two partners to coordinate
household responsibilities, shopping, errands and projects.

Built with Vue 3, TypeScript, Vite, Tailwind CSS, Supabase and Vite PWA. Supabase
is the source of truth for household data; the browser never stores shared tasks
or shopping data in `localStorage`.

## What’s here

- Email/password sign-up and sign-in with local confirmation-link redirects and
  resend support, password reset by email, one household per account, and
  secure seven-day partner invitation codes.
- Household creation seeds the eight shared categories, the six requested
  unassigned tasks, a monthly recurring groceries task and an empty grocery
  list exactly once.
- Task board and list views, search and category/priority filters, assignment,
  reminders, recurrence, tags, comments, task completion history and deletion.
- Shared and creator-only private tasks, protected by database Row Level
  Security across task reads, comments, activity, notifications and reminders.
- Six lightweight task-completion celebrations, including a special final-task
  moment, with reduced-motion support and an account-level opt-out.
- Monthly grocery and general shopping lists with quantities, prices, assignment
  and a persistent purchased-items history.
- A unified Activity timeline for household actions and personal updates,
  including unread indicators and mark-read controls.
- Dashboard task shortcuts, month selector, and dated record of tasks completed
  and added during the selected month.
- Installable app shell with an update prompt. Offline mode is deliberately
  read-only: the last view stays in memory, while writes are disabled until
  Supabase is reachable. Shared records are not cached or replayed from stale
  local data.
- Row Level Security, a two-member household limit, server-verified invitation
  hashes and transactional recurring-task completion.

## Local development

Requirements: Node.js 20.19+ (or 22.12+) and npm.

```sh
npm install
cp .env.example .env.local
# Set the Supabase URL and publishable/anon key in .env.local.
npm run dev
```

If the Supabase values are absent, KwaDyani shows its backend setup screen. It
does not silently switch to demo data.

## Supabase setup

1. Create a Supabase project and copy its **Project URL** and **publishable key**
   (or legacy `anon` key). These are browser-safe keys; never use a service-role
   key in Vite environment variables.
2. In **Authentication → URL Configuration**, allow the local redirect URLs
   `http://localhost:5173/**`, `http://localhost:5175/**`, and
   `http://127.0.0.1:5175/**` (or the port Vite selects). For the deployed
   project, set the Site URL to `https://kwadyani.vercel.app` and allow that
   origin and its `/**` paths. Decide whether email confirmation is required
   in **Authentication → Providers → Email**.
3. Apply all migrations from the repository root. The CLI is preferred because
   it applies and records migrations in one step:

   ```sh
   npx supabase login
   npx supabase link --project-ref YOUR_PROJECT_REF
   npx supabase db push
   ```

   Alternatively, paste
   [`supabase/migrations/202612280001_initial_schema.sql`](./supabase/migrations/202612280001_initial_schema.sql)
   and then each later migration in
   [`supabase/migrations/`](./supabase/migrations/) into the Supabase SQL Editor
   in version order and run them. A manual SQL Editor run does not update the
   CLI migration history. Before a later `db push`, log in and link the project,
   then mark each manually applied version:

   ```sh
   npx supabase migration repair --status applied 202612280001
   npx supabase migration repair --status applied 202612280002
   npx supabase migration repair --status applied 202612290001
   ```

4. Add `.env.local`:

   ```dotenv
   VITE_SUPABASE_URL=https://YOUR_PROJECT_REF.supabase.co
   VITE_SUPABASE_PUBLISHABLE_KEY=YOUR_PUBLISHABLE_KEY
   ```

5. In **Database → Publications**, the migration enables Realtime for the
   household tables. Confirm `supabase_realtime` is available in the project.
6. Create the first account, create a household, then share its invitation code
   with the second account. Invitation codes are random, stored only as SHA-256
   hashes, single-use and expire after seven days.

The migrations create the auth profile trigger, seeded categories and household
data, membership limit, indexes, activity and notification triggers,
invitation/completion/reminder RPCs and RLS policies. The follow-up migration
fixes household task seeding validation. Migration `202612290001` adds private
task visibility, creator-only task/comment access, private-safe activity and
reminder handling, and the per-account celebration preference. Existing tasks
remain shared. No frontend service-role secret is required.

## Vercel deployment

KwaDyani is live at **[https://kwadyani.vercel.app](https://kwadyani.vercel.app)**.
The production URL was verified to return the app’s sign-in screen. The Vercel
project uses the `VITE_SUPABASE_URL` and `VITE_SUPABASE_PUBLISHABLE_KEY`
environment variables for Preview and Production, `npm run build`, and `dist`
as its output directory. The included [`vercel.json`](./vercel.json) supplies
the SPA rewrite and basic response headers.

The current production deployment was made with the Vercel CLI. To enable
automatic deployments from GitHub, connect `Dyani101/KwaDyani` in the Vercel
project’s **Settings → Git** and set `main` as the production branch. Until
that connection is enabled, deploy updates from the repository root with:

```sh
npx vercel deploy --prod
```

## Offline and notifications

The service worker caches the static application shell for installation and
offline launch. It does **not** cache Supabase data or queue offline writes;
this avoids silently overwriting newer partner changes. Reconnect to continue
editing. Due-time reminders are delivered in-app the next time a household
member opens the connected app. Push delivery requires a separately configured
push service and VAPID keys; no push credentials or third-party push service are
included.

## Quality checks

```sh
npm test
npm run typecheck
npm run lint
npm run build
```

The SQL-level private-task/RLS integration tests are in
[`supabase/tests/private_tasks.test.sql`](./supabase/tests/private_tasks.test.sql)
and can be run against a local Supabase stack with `npx supabase test db`.
Vitest covers celebration selection, reduced motion, confirmation gating and
duplicate completion prevention.

The configured Supabase project has migrations `202612280001` and
`202612280002` applied. Its schema was verified to contain 11 public tables,
27 RLS policies and six Realtime tables. Household creation and all six seeded
tasks were exercised in a rollback-only transaction; persistent household and
task counts remain zero until the account owner creates their home. Account
sign-in, partner acceptance and two-account Realtime behavior still require
testing with the household's accounts. The production sign-in screen is live at
[https://kwadyani.vercel.app](https://kwadyani.vercel.app); account and
two-partner synchronization still need end-to-end testing.
Apply migration `202612290001` before using private tasks or the celebration
preference in the configured production project.
