# nz-push: alert pushes for the proctor's iPhone

When a student's alert opens in a running session, `nazaha.tg_push_alert` (migration 054) queues one row
per proctor phone in `nazaha.push_outbox`. This function claims the queue (`nz_push_claim`), sends each row
to Apple (APNs, HTTP/2, provider token) and reports back (`nz_push_done`).

## How it is started

Two triggers, both included in the free plan:

1. **Database webhook** on `INSERT` into `nazaha.push_outbox`: the normal path. The function answers at
   once and keeps working for up to 20 seconds, because a row is held six seconds before it is sent
   (a proctor whose app is alive is rung by the app itself and the push is dropped).
2. **A call every minute** (pg_cron + pg_net): the backstop for a webhook that was lost and for retries.
   A push older than two minutes is never sent, so the backstop can only save an alert once.

Realtime, a long-running worker and a queue product were not used: each needs something that is not
there today, and the queue is small (one row per alert and proctor).

## Setup (not done yet; nothing here has been created)

1. **Apple developer account**
   - Certificates, Identifiers & Profiles > Identifiers > `jo.nazaha`: enable **Push Notifications** and
     **Time Sensitive Notifications**, save.
   - Keys > `+` > tick **Apple Push Notifications service (APNs)** > Continue > Register > download the
     `AuthKey_XXXXXXXXXX.p8` file (it downloads once). Note the Key ID and the Team ID.
2. **Database**: apply `supabase/migrations/054_push.sql`.
3. **Secrets** (typed by the owner, never committed):
   `supabase secrets set NZ_APNS_KEY_ID=<key id> NZ_APNS_TEAM_ID=<team id> NZ_APNS_KEY="$(cat AuthKey_<key id>.p8)"`
4. **Deploy**: `supabase functions deploy nz-push` (JWT verification stays on).
5. **Webhook**: Dashboard > Database > Webhooks > Create. Table `nazaha.push_outbox`, event `Insert`,
   type Supabase Edge Function, function `nz-push`, method POST, timeout 5000 ms, and "Add auth header
   with service key". The function refuses any caller without that key.
6. **Every minute**: Dashboard > Integrations > Cron > Create job, schedule `* * * * *`, type Supabase
   Edge Function, function `nz-push`, method POST, with the same service key header.
7. **App**: a build made from this branch (the entitlements file now carries `aps-environment`).

Until step 3 the function answers 503 and claims nothing; queued rows expire by themselves.

## Checking it

- `select * from nazaha.push_tokens;` shows a row after a proctor opens a session on an iPhone.
- An alert in a running session adds rows to `nazaha.push_outbox`; they disappear within seconds.
- Function logs show `apns answered <status> <reason>` only for refused pushes. `BadDeviceToken` on every
  push means the token's environment and the build do not match (a debug build registers as `sandbox`).

## What a push contains

Title: what happened ("A student left Nazaha"). Body: seat and exam name. Sound: the proctor's chime.
No student name, number or account id. The identifier that lets the push and the app's own notification
replace each other is an MD5 of session and account ids.

## Removing it

Delete the webhook and the cron job, then run `supabase/rollback/054_push.sql`.
