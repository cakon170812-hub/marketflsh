# Android FCM outbox · review dry run

This extends only the isolated backend review. It has **no trigger, cron, deployment, actual Firebase adapter, network requests, or balance writes**. The only executable dispatch adapter is a scripted in-process mock. Apply the registration candidate, then the outbox candidate, only against a throwaway database for review.

- A **trusted producer**, not an app user, supplies owner and canonical reward key to the enqueue RPC. Before enqueue and again before an attempt, existing server-side reward rules and active exact installation bindings must still match. Wrong owner, expired, settled and revoked-session records are not dispatched. No canonical producer is connected yet, and the Web Push batch stays independent.
- Unique owner/key/installation/binding/generation prevents duplicate work even after the row reaches a terminal state. Workers lease bounded batches using `FOR UPDATE SKIP LOCKED`, two-minute leases and unpredictable lease tickets. A later lease invalidates the earlier ticket; accepted and failed rows cannot be re-leased. The review simulates separate pulls/expired leases in one local engine; multi-connection PostgreSQL staging concurrency remains to verify.
- The queue holds no raw registration tokens and no amounts. Preflight gives only the trusted adapter the current token and comparison fingerprint; never persist or log these or return them from a user-facing service. The envelope uses generic lockscreen copy and a fixed Android tag for retry dedupe. No callback or URL can run a claim.
- Retry 408/429/5xx or a transient/auth failure with bounded jitter and Retry-After. Do not deactivate on an auth/project error. Only explicit 404 plus FCM UNREGISTERED blocks the exact token; newer rotations or new bindings are not invalidated. Blocking an FCM token is separate from the explicit sign-out tombstone, so a later valid token can refresh on the same binding. Worker errors are sanitized counters only. Delivery remains at-least-once if the provider accepted but an acknowledgment was lost; the Android tag and an independent claim operation protect the user experience and balance.
- Retention still needs a reviewed native-only cleanup job for terminal rows and invalid fingerprints, retaining enough dedupe history for the maximum accepted creation/lookback and retry window. Do not enable a live scan indiscriminately for historical rewards.
- Remaining activation gates: server-owned canonical event producer, private approved FCM HTTP v1 auth and egress, permissions/privacy review, parallel workers in staging, approved Firebase Android project and same package, installed signed native build, Android 13+ prompts and cold/warm tap tests, owner approval before any send.

Run synthetic local tests after installing the pinned review dev dependency:
```sh
npm install --no-save --ignore-scripts --no-audit --no-fund @electric-sql/pglite@0.6.3
node test.mjs
node test-outbox.mjs
```
