# 549Work

Public project marketplace built with SvelteKit, Supabase, and Vercel. Anyone can browse open project requests; Google sign-in is required to publish a request. The client sets their offered budget when publishing.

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

- Import this repository into Vercel. The SvelteKit Vercel adapter builds the application and API endpoints.
- Add `PUBLIC_SUPABASE_URL` and `PUBLIC_SUPABASE_ANON_KEY` to Vercel project environment variables.
- In Supabase Auth URL Configuration, set the production site URL and add `https://<your-vercel-domain>/**` to allowed redirect URLs.
- Never put a Supabase `service_role` key in this frontend project.

The project request list is public. Publishing is protected by Supabase Auth and database row-level security. Each signed-in user receives 100 points per UTC calendar month; one publication costs 10 points. The database creates a fresh monthly balance on first use in that month, and any unused points expire rather than rolling over. The balance and deduction are enforced atomically by Supabase RPC functions, not by the browser.

## Assignment and PayPal payment foundation

The Supabase schema also provides project-interest records, administrator assignment with a 50% or 100% initial-payment choice, seller PayPal merchant fields, and a payment ledger. The administrator can connect the receiving account from **My account → Settings** using PayPal Partner Referrals. The server verifies merchant status with PayPal before setting `paypal_onboarded`. Once an administrator assigns an onboarded professional, the client-owned order can be created through `POST /api/paypal/create-order`; after PayPal approval, capture through `POST /api/paypal/capture-order`. The verified PayPal webhook at `/api/paypal/webhook` marks a project `in_progress` only after a completed capture matches the stored amount, currency, and assigned seller.

Configure `PAYPAL_MODE`, `PAYPAL_CLIENT_ID`, `PAYPAL_CLIENT_SECRET`, `PAYPAL_PARTNER_MERCHANT_ID`, `PAYPAL_PARTNER_ATTRIBUTION_ID`, `PAYPAL_WEBHOOK_ID`, and `PUBLIC_SITE_URL` in Vercel. Partner Referrals requires PayPal partner approval and the corresponding API permissions; use matching sandbox or live credentials and partner merchant ID. Register `https://<domain>/api/paypal/webhook` for `PAYMENT.CAPTURE.COMPLETED`, `MERCHANT.ONBOARDING.COMPLETED`, and `MERCHANT.PARTNER-CONSENT.REVOKED`. Never expose the service-role key or PayPal client secret in `PUBLIC_*` variables.
