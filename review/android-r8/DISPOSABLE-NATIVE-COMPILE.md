# Disposable R7-shaped / R8 native build acceptance

## Provenance and findings

- Newest recovered genuine source is Library **DFC_Z40_ANDROID.zip**, exact archive SHA-256 `9b43d177fb6d0a8db4e2ef5ad6431fa6f7091b2ed360d23eb7da68404df9adc9`. Its activity is unrelated to the custom native installer. The unsigned R6 signing kit is not source; its instructions switch signing identity and do not cover in-place migration.
- The closest known installer source is [installer41/MainActivity.java at immutable commit bd5ff399](https://github.com/cakon170812-hub/marketflsh/blob/bd5ff399d299faf5d3698531b32e4becc930bdfb/installer41/MainActivity.java), Git blob `efca2c69ee1289a2ae61ead39c3c659ea2b281f6`. R7 DEX API and constants agree with that Java for the `DfcAndroid41.showUpdater()` interface, localhost/focus check, cache-first download, checksum/package/version/signer checks, native consent screen, and private FileProvider install handoff. The published R4 binary instead includes a folder chooser path not present in R7 or this current Java. R6/R7 actual classes.dex are byte-identical. This is strong behavior/source evidence, **not** a proven reproducible release build.
- The Java's own `android-stable/info.json` channel currently points to old R5 (code 46), separate from the R7 visible Android download link and from web OTA. R7 embedded `juego-z41-r7.html` links to its web guide and has no native-installer invocation. Preserve channels, do not mutate `android-stable`, do not interpret a stale binary channel as OTA.
- Public R7 has a non-exported FileProvider `com.dominoflashcoin.app.fileprovider` with app-cache URI grants, `REQUEST_INSTALL_PACKAGES`, package `com.dominoflashcoin.app`, code 48, name version `0.12Z.41`, minSDK 23/target+compile 35, sensor landscape, backup off and `https://localhost` Capacitor storage origin. Confirm the candidate merged manifest retains these, plus exact Android 13 permission for R8.
- Smoke prep verifies the archive, reads only allowlisted Gradle/resources paths plus the exact immutable public Java. Never extracts the complete archive, touches any signing setup, or copies any private file to a repository. The scratch build includes an offline-only test page and removes all Gradle release variants. The pure transformation was run successfully in memory against the genuine Library archive and the pinned Java, then through the R8 overlay. No SDK, emulator, Gradle executable, adb, KVM or Docker was available on the attached cloud tool, so no native compilation or instrumentation run occurred here.

## Run on an authorized disposable Android build host

Prerequisites: Python 3.11+, trusted Java 17+ toolchain, Node, SDK/API 35/build-tools, Chrome-compatible Android WebView, and disposable Android emulator. Use owner-provided safe transfer of the Library archive to that host; do not upload the ZIP or any environment auth/key files to GitHub. Fetch only the pinned public MainActivity source. Prepare twice to two **new** dirs on the isolated host:

```bash
python3 prepare-disposable-native-smoke.py DFC_Z40_ANDROID.zip \
  --main-activity MainActivity.java --smoke-test R8NativeSmokeTest.java --prepare /absolute/disposable/base48

python3 prepare-disposable-native-smoke.py DFC_Z40_ANDROID.zip \
  --main-activity MainActivity.java --smoke-test R8NativeSmokeTest.java --prepare /absolute/disposable/push49

python3 apply-review-overlay.py --apply-project /absolute/disposable/push49
```

Before a build, use the disposable user's home, **independent** test-only Android user home and Gradle home; neither path may be the original user's home or signing environment. Use the same temporary test signer for both builds. On each `base48` and `push49`, use `npm ci`, `npx cap sync android`, and from `android/`, `./gradlew :app:assembleDebug :app:assembleDebugAndroidTest`. This includes only the offline page. No Firebase configuration is needed to check plugin registration metadata, and this harness will never call registration or send a real notification. Run no release variant.

Verify the compiled baseline and overlay using `apksigner verify --print-certs` and `aapt2`. They must share a **test** signer and that signer must be **different** from the original public R7 certificate SHA-256 `9A:10:A8:E7:62:5B:72:40:F5:57:8D:D1:D4:5F:8C:9D:71:A3:80:04:F4:CE:AF:FC:18:A1:5D:2C:79:6B:62:E4`. Verify exact package, versions 48 and 49, merged manifest, and no unrelated Firebase resources in the no-config fixture. Stop if any mismatch.

Use a fresh emulator, verify `adb -s emulator-5554 shell getprop ro.kernel.qemu` is `1` (substitute only the actual verified emulator serial). No production phone. Install baseline debug APK and its debugAndroidTest APK; run the test instrumentation and require success. Then `adb … install -r` the code49 debug APK **without uninstall, reset or clear-data**, update its instrumentation APK, and repeat instrumentation. The test asserts correct localhost, installer JavaScript method presence, CapacitorUpdater availability, expected PushNotifications plugin only on overlay, and previously written synthetic preferences and WebView localStorage remain. It never calls the installer method, Firebase token registration, or network. Keep emulator offline for native-only smoke; use a distinct approved Firebase test project/device later.

## Release remains separately blocked

A positive synthetic result would establish buildability and in-place storage on the reviewed test candidate, not exact R7 installer reconstruction or production FCM. The release review still needs: actual source-equivalence evidence and real install flow against an isolated binary/OTA copy; current approved web bundle including all pending verified features; owner-approved Firebase Android client configuration and controlled registration/delivery tests; original authorized signer confirmed by public fingerprint; successful real R7-to-R8 update with session/data preserved. The disposable project structurally cannot build release; do not reuse it as a production checkout or change any Android download, OTA or stable catalog link.

## Separate GitHub Actions smoke route

The allowlisted genuine Library check above runs locally only; the private ZIP never enters GitHub. The review workflow `.github/workflows/dfc-review-native-r8-smoke.yml` recreates a public Capacitor 7.6.10 scaffold with the same pinned runtime dependencies, the pinned public installer Java source, and an offline synthetic page. Its debug-only package holds prerequisite permission, provider and origin assumptions; it is **not** a release clone. It deliberately leaves Firebase Android client configuration absent, keeps the emulator in airplane mode, never calls registration or the download bridge, verifies the synthetic signer differs from the public R7 certificate, and uploads no APK, key, cache, or private archive. Android team must still validate true application web/deep-link, FCM test configuration, verified source and original signer separately.

Verified [CI run 50664116345](https://github.com/cakon170812-hub/marketflsh/actions/runs/50664116345) on public scaffold: real Gradle baseline (48) and candidate (49) compiled, same distinct synthetic signer, sandbox emulator in airplane mode, 1 instrumentation test passed before and after in-place upgrade, and APK not exported. Genuine archive preparation remained the separate in-memory check. This test proves native plumbing and storage continuity under a synthetic identity, not a release signature nor real push delivery.
