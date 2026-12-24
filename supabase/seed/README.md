# University directory seed

Reference data for `nazaha.university_domains`, the table `nz_login_route` reads to tell a student
"your university is known but has not joined". A row here signs nobody in.

| File | What it is |
|---|---|
| `universities.csv` | One row per university in Jordan, Saudi Arabia, the UAE and Egypt. |
| `university_domains.csv` | One row per email domain, with the sign-in method and the evidence for it. |
| `load_university_domains.sql` | Adds and renames rows in `nazaha.university_domains`. Never deletes. Safe to run twice. |

## `universities.csv`

`university` stable id (`jo-hu`) · `country` · `name_ar` · `name_en` · `city` ·
`sector` (public, private, national, technological, international, branch, special) ·
`students` (empty: no per-university figure was read from a reliable source) · `web_domain` ·
`email_domains` and `student_email_domains` (space separated) · `source` (the list the row was taken from).

## `university_domains.csv`

- `audience`: `student`, `staff` or `all`.
- `method`: `microsoft`, `google`, `other` or `unknown`. `unknown` means not checked, not "neither".
- `ms_tenant_id`: filled only when the tenant's public OpenID configuration returned it and the
  `issuer` and `jwks_uri` fields agreed.
- `mx`: mail provider seen in DNS. Mail and sign-in can differ: `hu.edu.jo` receives mail at Google and
  signs in with Microsoft.
- `confidence`: `high` tenant id read and (mail at Microsoft or already in production);
  `medium` one live signal, or the university's own guide; `low` indirect (a ministry programme page).
- `evidence`, `evidence_url`, `checked_on`.
- `dns_status`: `live` looked up on `checked_on`; `listed` already in production (checked against DNS on
  2026-12-22 by migration 037); `unverified` taken from memory of the university's site and not looked up.

Only `live` and `listed` rows are in the loader. Treat `unverified` rows, and every student subdomain
among them, as candidates to check, not as facts.

## Loading

    psql ... -f supabase/seed/load_university_domains.sql

The loader writes the three columns the table has today (`domain`, `name`, `country`). The remaining CSV
columns are for the columns proposed for migration 044.
