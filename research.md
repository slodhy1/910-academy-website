# Phase F2 research — legacy customer migration parser + bulk grant

## Locked plink → slug mapping (canonical full IDs)

13 GRANT entries → 9 distinct slugs. Confirmed every plink ID exists in `migration/plink-discovery.md`.

| Plink ID (full) | Slug | Notes |
|---|---|---|
| `plink_1QcbLsBgZ35gA9jqDXP8JSbf` | `jt-visuals-workshop` | active live plink |
| `plink_1Qf2MdBgZ35gA9jqyaYf2ttB` | `jt-visuals-workshop` | legacy "JT Visuals Stack" — 386 charges |
| `plink_1RRO7iBgZ35gA9jqKBDBaODl` | `lucid-horizon-workshop` | active |
| `plink_1QuNQOBgZ35gA9jqgLLlOTu4` | `3d-made-easy` | active |
| `plink_1RC7huBgZ35gA9jqSmYjhGD7` | `known-productions-workshop` | active |
| `plink_1T7RW4BgZ35gA9jq2Su2lSph` | `instagram-masterclass` | legacy "IG Makeover Skool Discount" — 29 charges |
| `plink_1T7i3JBgZ35gA9jq7OB9is8h` | `instagram-masterclass` | legacy $47 promo — 7 charges |
| `plink_1TUFAsBgZ35gA9jqLaeS67Ob` | `four-horsemen-part-1` | active |
| `plink_1TUFBlBgZ35gA9jqsEBVmujH` | `four-horsemen-part-2` | active |
| `plink_1T2M0OBgZ35gA9jqwrf0vCKt` | `four-horsemen-part-1` | pre-order — Part 1 only per spec |
| `plink_1Sxr6pBgZ35gA9jqaJcQNLTa` | `910-sales-system` | active |
| `plink_1RhJb8BgZ35gA9jq09fQh1JP` | `910-admin-assistant` | active ($299) |
| `plink_1RgXtrBgZ35gA9jqkFuZGDs8` | `910-admin-assistant` | archived $91 → grant access at current slug |

Every other plink in `migration/plink-discovery.md` (58 plinks) → SKIP.

## Live products table — slug → UUID (captured from prod Supabase)

| slug | uuid | status | price_cents |
|---|---|---|---|
| `3d-made-easy` | `dcfbf8f4-f1aa-45ac-88d5-641cd8db47e4` | active | 9100 |
| `910-admin-assistant` | `71fe20f3-fb15-45a8-8779-05f726dff748` | active | 29900 |
| `910-sales-system` | `2dbae3c0-5168-43d9-94cb-d6200134f61b` | active | 29900 |
| `four-horsemen-part-1` | `6366da90-609c-4619-a1c4-336c3f555752` | active | 9100 |
| `four-horsemen-part-2` | `a143c6e7-41e0-483f-92a8-688204409aa3` | active | 9100 |
| `instagram-masterclass` | `87b86c71-a927-4922-94d2-5c94a2644c61` | active | 9100 |
| `jt-visuals-workshop` | `e4b9cc80-fc62-4c49-814e-301cece9019f` | active | 9100 |
| `known-productions-workshop` | `a9d89a5c-1499-4d9d-99fd-b593333884ca` | active | 9100 |
| `lucid-horizon-workshop` | `77815730-ba54-4583-b4db-34baf162311c` | active | 9100 |

**All 9 slugs present and active.** No missing rows. No need to halt.

## Schema constraints (from migrations 0001-0005)

```sql
-- public.customers
create table customers (
  id uuid default gen_random_uuid() primary key,
  created_at timestamptz default now() not null,
  email text not null unique,                    -- ← upsert key
  full_name text,
  stripe_customer_id text unique,
  auth_user_id uuid references auth.users(id) on delete set null  -- nullable
);

-- public.customer_products
create table customer_products (
  id uuid default gen_random_uuid() primary key,
  created_at timestamptz default now() not null,
  customer_id uuid references customers(id) on delete cascade not null,
  product_id uuid references products(id) on delete cascade not null,
  stripe_session_id text,
  amount_paid_cents integer,
  unique(customer_id, product_id)               -- ← upsert key for grants
);
```

**Both tables have natural upsert keys:**
- `customers.email` UNIQUE → upsert by email
- `customer_products(customer_id, product_id)` UNIQUE → upsert per grant

`customer_products.stripe_session_id` is **not** unique (we don't have a session ID to track per migrated row anyway — the CSV has charge IDs, not session IDs). We'll store the charge ID in this column for traceability.

## Bulk-grant approach

Per customer:
1. `supabase.from("customers").upsert({ email, full_name, ... }, { onConflict: "email" })`
   - Returns the `id` (existing or newly inserted)
   - `auth_user_id` left NULL (per hard rule — migrated customers create their own auth account)
2. For each purchase: `supabase.from("customer_products").upsert({ customer_id, product_id, stripe_session_id: charge_id, amount_paid_cents }, { onConflict: "customer_id,product_id", ignoreDuplicates: true })`
   - `ignoreDuplicates` so re-runs don't update timestamps or amounts

**Idempotency:** `customers.email` upsert returns existing row on conflict; `customer_products` ignoreDuplicates skips known grants. Re-running the migration is a no-op.

## Filter logic per spec (first match wins)

Order matters — first match short-circuits:

| # | Filter | What it removes |
|---|---|---|
| a | `Status !== "Paid"` | refunds, failed, disputed, in-progress |
| b | `Amount Refunded == Amount` | full-refund edge cases that slipped past Status |
| c | `Payment Link ID` empty | invoice / manual / Connect charges |
| d | `Payment Link ID` not in GRANT set | every plink not in the 13-entry mapping |
| e | Email matches `/^(shayan\.lodhy\|slodhy.*)@gmail\.com$/i` OR equals `hello@studio910pb.com` | internal test purchases |
| f (FLAG, don't drop) | Email == `atran3302@gmail.com` | flag for manual review |

Counters maintained per filter for the audit table.

## Atran flag — quick scan

`atran3302@gmail.com` appears once in the discovery file as the sample email for `four-horsemen-part-2` (active plink, 1 charge, dated 2026-05). Likely a real customer who bought Part 2 only. Will surface as a single review-queue row.

## Customer-name fallback

Per spec: use `Card Name` column (CSV header `Card Name`); fallback to email local-part if empty. Some Stripe exports also have `Customer Description` and `Shipping Name` — those are alternative sources but the spec is explicit, so `Card Name` only.

## Dedup logic

For each `(email_lower, slug)` pair, keep the row with the EARLIEST `Created date (UTC)`:
- Same customer bought the same workshop multiple times (paid twice via different plinks, or refunded-and-rebought) → keep the first paid charge
- Different customer, same email casing → already deduped via lowercase email key

A customer with multiple distinct slugs gets multiple grants — that's expected (customer_products allows N grants per customer).

## Files to create

| File | Purpose |
|---|---|
| `migration/plink-mapping.json` | Source-of-truth mapping checked in alongside the data |
| `scripts/migrate-stripe-customers.mjs` | Parser + review-file generator (Step 4) |
| `migration/migration-review.md` | Human-readable audit before write phase (Step 4 output) |
| `migration/migration-data.json` | Deduped customer + grant data (Step 4 output, Step 6 input) |
| `scripts/apply-stripe-migration.mjs` | Bulk-grant executor (Step 6) |

## Risks / soft warnings

1. **Card Name may be empty** for many older charges. Falling back to email local-part means some customers will be named e.g. "richmondarhin" — clean enough for now; user can rename in `/account/settings`.
2. **`stripe_customer_id`** column on customers is unique. We have Stripe's `Customer ID` column in the CSV. Plan: populate it on insert when present; on conflict, don't touch (preserves whatever was already there from a real Stripe Checkout flow). This avoids unique-constraint conflicts when the same email had multiple Stripe customers historically.
3. **`Amount` parsing**: Stripe export uses dollar format ("91.00"). Convert to cents via `Math.round(Number(amount) * 100)`. Edge case: empty/non-numeric `Amount` → log + skip (shouldn't happen for Status=Paid rows but defensive).
4. **Amount Refunded** is a separate column. Compare `Number(amountRefunded) >= Number(amount)` for the full-refund check (uses ≥ to catch partial-refund edge cases that round to equal).
5. **CSV column names** — the discovery file already cataloged them: `id, Created date (UTC), Amount, Amount Refunded, Currency, Description, Refunded date (UTC), Status, Card ID, Card Name, Customer ID, Customer Description, Customer Email, Shipping Name, ...`. Plan uses these exact names.
6. **Pre-order Four Horsemen plink_1T2M0O*** — 20 charges, $91, dated 2026-02. Per user: grant Part 1 only. Customers who bought this got the **bundle pre-order** but only Part 1 has been published (Part 2 launched later via separate plink). Spec is locked; no judgment to apply.
7. **Archived $91 Admin Assistant `1RgXtr*`** — 87 charges. These customers paid $91 for the original Admin Assistant. Current product is $299. Per user: grant access at the current slug. Doesn't matter that they paid 1/3 the current price — they get the same content.
8. **No auth.users created.** Customers entries have `auth_user_id = NULL`. They sign up themselves later; the middleware self-heal links by email when they do.
9. **Bulk size**: based on F1 numbers, the 13 GRANT plinks have these rough volumes — most are < 100 charges except `1Qf2Md*` (386) and `1QcbLs*` (140). Total target: ~1,000 grants across ~900 customers. Sequential upserts complete in seconds.

## Open items

- **`atran3302@gmail.com`**: 1 row, Four Horsemen Part 2, 2026-05. The discovery file shows it as the sample email for the active part-2 plink. Likely a real customer (Tran is not on the test-account regex). Will surface in the review queue regardless — Shayan calls it.
- **Customer-products `stripe_session_id` column**: spec says no session IDs available. We'll store the Stripe `id` (charge ID, prefix `ch_` or `py_`) in this column for traceability. The webhook stores actual session IDs (`cs_...`); migration uses charge IDs. They're distinguishable by prefix.
