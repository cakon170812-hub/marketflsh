# Prueba integrada Android · puente, handler y PostgreSQL local

Strict fixture pins the exact reviewed bridge from commit `760a267698c2d2ebdfc03cd9c71eaa1c8846c956`. The copy in this branch remains under `review/`; it is not loaded by the existing website or any released APK. CI uses Node, a fake Capacitor object, PGlite and scripted provider outcomes. The exact SQL functions and device request handler run without a production database, Google account, actual push, APK signing or credentials. The Auth service is a fixture with two allowlisted synthetic user/session pairs; PostgreSQL additionally checks the same synthetic `auth.sessions` rows.

## Comprobaciones
- Mount and cold start do not request permission or register a device. Denied permission leaves no registration; opt-in links a device only through the verified request identity and SQL.
- The native outbox deduplicates repeated pending events, and a mocked accepted delivery supplies only the canonical owner/key shape. Same-session duplicate callbacks open the one canonical detail only once in the running client; extra URL/amount fields have no effect. A settled or another account's reward does not open and reward records are not changed.
- A cold tap waits for authenticated session restore. Changing from A to B while A's canonical resolver is suspended prevents A's UI route. The sign-out fence blocks callbacks and opt-in during a suspended exact revoke, rejects a momentarily empty auth update and the departing session, and reopens only on the appropriate auth transition. A native permission prompt cannot escape from an enable call suspended before logout, and already-started late registration cannot revive the revoked binding.
- Dedupe of UI openings is scoped to an active bridge instance/session; restarting the app or after bounded-cache eviction is not a guarantee of once-only presentation. Reward credit must remain idempotent in the official claim path; these tests deliberately never call it.

The old isolated bridge `d7853265` originally reproduced an arrival opening a reward during sign-out. Tests run in strict mode by default. Next: actual Android sender, controlled Supabase staging, real push permissions and cold/warm callbacks on devices, actual signed APK after owner review. No promotion or merge is configured here.

From `review/android-native-push-backend`, after the pinned PGlite test dependency is installed:
```sh
node test-client-integration.mjs ../android-push-client.mjs
```
