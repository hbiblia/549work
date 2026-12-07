# 549Work

Public project marketplace built with Astro, Supabase, and Vercel. Anyone can browse open project requests; Google sign-in is required to publish a request. The client sets their offered budget when publishing.

## Local setup

1. Copy `.env.example` to `.env` and fill in the Supabase project URL and anon/publishable key.
2. In the Supabase SQL editor, run `supabase/schema.sql`.
3. In Supabase Authentication, enable the Google provider and configure its OAuth credentials and redirect URLs.
4. Install and start:

   ```sh
   npm install
   npm run dev
   ```

## Deploy

- Import this repository into Vercel. The Astro static build is detected automatically.
- Add `PUBLIC_SUPABASE_URL` and `PUBLIC_SUPABASE_ANON_KEY` to Vercel project environment variables.
- In Supabase Auth URL Configuration, set the production site URL and add `https://<your-vercel-domain>/**` to allowed redirect URLs.
- Never put a Supabase `service_role` key in this frontend project.

The project request list is public. Publishing is protected by Supabase Auth and database row-level security. Each signed-in user receives 100 points per UTC calendar month; one publication costs 10 points. The database creates a fresh monthly balance on first use in that month, and any unused points expire rather than rolling over. The balance and deduction are enforced atomically by Supabase RPC functions, not by the browser.
