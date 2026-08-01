# Linehouse SaaS

Multi-tenant booking + CMS platform for laundry and cleaning companies.

Each business ("tenant") gets:

- A branded public booking page at `/[slug]`
- An admin CMS to manage services, pricing, branding, staff, and bookings
- Staff logins with role-based access
- Full data isolation via Supabase Row-Level Security

## Stack

- **Frontend / App**: Next.js 16 (App Router), TypeScript, Tailwind CSS
- **Backend / Auth / DB**: Supabase (Postgres + Auth + RLS + Storage)
- **Payments** (planned): Stripe Checkout + subscriptions
- **Email** (planned): Resend or Postmark
- **SMS** (optional): Twilio

## Quick start

### 1. Clone & install

```bash
git clone https://github.com/xtremebabatee-cell/linehouse-saas.git
cd linehouse-saas
npm install
```

### 2. Create a Supabase project

1. Go to [supabase.com](https://supabase.com) and create a new project.
2. In the SQL Editor, paste and run the entire contents of  
   `supabase/migrations/001_initial_schema.sql`
3. Create a Storage bucket named `logos` (public, 2 MB limit, image MIME types only).
4. Copy your project URL and anon key into `.env.local`:

```bash
cp .env.example .env.local
# edit .env.local with your Supabase values
```

### 3. Run locally

```bash
npm run dev
```

Open [http://localhost:3000](http://localhost:3000).

### 4. Create a platform owner

After first signup, set the user’s role:

```sql
UPDATE users SET role = 'platform_owner', tenant_id = NULL WHERE email = 'you@example.com';
```

## Project structure

```
src/
  app/
    page.tsx                 # Marketing landing
    login/                   # Auth
    onboarding/              # Tenant self-serve signup wizard
    dashboard/               # Tenant owner/staff CMS
    admin/                   # Platform owner panel
    [slug]/                 # Public branded booking page
  lib/supabase/              # Browser + server clients + middleware
  types/database.ts          # Shared TypeScript types + pricing tiers
supabase/
  migrations/
    001_initial_schema.sql   # Full schema, RLS policies, seed catalog
```

## Database highlights

Tables: `tenants`, `users`, `service_categories`, `master_services`, `services`, `addons`, `bookings`, `audit_logs`, `staff_invites`

- 18 seeded master services across Laundry & Garment Care + House & Property Cleaning
- Automatic unique slug generation
- Booking reference codes
- RLS: every tenant-scoped table filters by `tenant_id`; platform owners bypass via `is_platform_owner()`

## Build status vs original spec

| Prompt | Feature | Status |
|--------|---------|--------|
| 1 | Multi-tenant schema + RLS + seed | Done (SQL) |
| 2 | Auth + roles + audit foundation | Core done |
| 3 | Tenant CMS dashboard | Skeleton |
| 4 | Onboarding wizard | Route placeholder |
| 5 | Public booking page | Basic category to service list |
| 6 | Platform owner panel | Basic tenant list |
| 7 | Transactional emails | Integrate Resend/Postmark |
| 8 | Security hardening checklist | Document and test |

## Suggested next steps

1. Finish onboarding wizard (create tenant + owner user + optional Stripe trial).
2. Expand dashboard: services toggle from master catalog, booking status updates, branding upload.
3. Build full multi-step booking flow at `/[slug]/book`.
4. Wire Resend for confirmation emails.
5. Add Stripe Checkout for plan selection.
6. Harden rate limits and run cross-tenant RLS tests.

## Pricing tiers (default)

| Tier    | Price  | Includes                                      |
|---------|--------|-----------------------------------------------|
| Starter | £19/mo | 1 location, 50 bookings/mo, email             |
| Growth  | £49/mo | 3 staff, unlimited bookings, SMS, branding    |
| Pro     | £99/mo | Unlimited staff, multi-location, priority     |

Adjust in `src/types/database.ts` → `PRICING_TIERS`.

## License

Private / proprietary — owned by the repository owner.
