#!/usr/bin/env python3
"""Review overlay for the user's Android source, never a signer or publisher.
Check the Library source with --inspect-archive, or apply only to an explicit
disposable checkout (new project directory) with --apply-project. No extraction.
"""
import argparse
import hashlib
import json
import re
import xml.etree.ElementTree as ET
from pathlib import Path
from zipfile import ZipFile

ROOT = "DFC_ANDROID_REPARACION/"
PKG = "com.dominoflashcoin.app"
PLUGIN = "@capacitor/push-notifications"
VER = "7.0.7"
INTEGRITY = "sha512-TgFsPV4uOez0RtFKsWPz3XCrLxc9th+UyAkillUY9vL6ezVKT35te9Sn4vGR0jeU2U0KUNU7Dt6oSCALnSiEKg=="
GRADLE = "android/app/build.gradle"
MANIFEST = "android/app/src/main/AndroidManifest.xml"
ACTIVITY = "android/app/src/main/java/com/dominoflashcoin/app/MainActivity.java"
SOURCES = ("package.json", "package-lock.json", "capacitor.config.json", GRADLE, MANIFEST, ACTIVITY)
ANDROID = "{http://schemas.android.com/apk/res/android}"
PIN = {
    "@capacitor/android": "7.6.10", "@capacitor/app": "7.1.2",
    "@capacitor/core": "7.6.10", "@capacitor/screen-orientation": "7.0.4",
    "@capacitor/status-bar": "7.0.6", "@capgo/capacitor-updater": "7.53.0",
}
LOCK_BLOCK = """// R8 review gate: app-level Firebase *client* configuration is injected only into
// the authorized local checkout. Never put its filename in the review artifacts.
def r8FirebaseFile = file('google-services.json')
if (r8FirebaseFile.isFile()) {
    def r8Firebase = new groovy.json.JsonSlurper().parse(r8FirebaseFile)
    if (!r8Firebase.client?.any { it.client_info?.android_client_info?.package_name == 'com.dominoflashcoin.app' }) {
        throw new GradleException('R8 Firebase Android client package does not match')
    }
    apply plugin: 'com.google.gms.google-services'
}
tasks.matching { it.name == 'preReleaseBuild' }.configureEach {
    doFirst {
        if (!r8FirebaseFile.isFile()) {
            throw new GradleException('R8 release blocked: approved Firebase Android client config missing')
        }
        if (!providers.gradleProperty('dfcR8ApprovedActivitySha256').isPresent()) {
            throw new GradleException('R8 release blocked: verified R7-compatible native activity hash required')
        }
        def r8Activity = file('src/main/java/com/dominoflashcoin/app/MainActivity.java')
        def r8Bytes = java.security.MessageDigest.getInstance('SHA-256').digest(r8Activity.bytes)
        def r8Hash = r8Bytes.encodeHex().toString()
        if (r8Hash != providers.gradleProperty('dfcR8ApprovedActivitySha256').get()
            || !r8Activity.text.contains('DfcAndroid41') || !r8Activity.text.contains('showUpdater')) {
            throw new GradleException('R8 release blocked: native installer parity not verified')
        }
    }
}
"""

def exactly(text, old, new):
    if text.count(old) != 1:
        raise ValueError("unexpected source context: " + old[:60])
    return text.replace(old, new, 1)

def js(obj):
    return json.dumps(obj, ensure_ascii=False, indent=2) + "\n"

def overlay(src):
    pkg = json.loads(src["package.json"])
    lock = json.loads(src["package-lock.json"])
    cap = json.loads(src["capacitor.config.json"])
    if cap.get("appId") != PKG or cap.get("webDir") != "www":
        raise ValueError("unexpected Capacitor app identity or web directory")
    if lock.get("lockfileVersion") != 3:
        raise ValueError("unexpected npm lock format")
    for k, want in PIN.items():
        if lock["packages"].get("node_modules/" + k, {}).get("version") != want:
            raise ValueError("dependency differs from verified base: " + k)
        pkg["dependencies"][k] = want
    pkg["devDependencies"]["@capacitor/cli"] = "7.6.10"
    pkg["dependencies"][PLUGIN] = VER
    lock["packages"][""]["dependencies"] = pkg["dependencies"]
    lock["packages"][""]["devDependencies"] = pkg["devDependencies"]
    lock["packages"]["node_modules/" + PLUGIN] = {
        "version": VER,
        "resolved": "https://registry.npmjs.org/@capacitor/push-notifications/-/push-notifications-" + VER + ".tgz",
        "integrity": INTEGRITY,
        "peerDependencies": {"@capacitor/core": ">=7.0.0"}
    }
    cap["appName"] = "Dominó Flash Coin"
    cap["plugins"]["CapacitorUpdater"].update(autoUpdate=False, resetWhenUpdate=True)
    # Native plugin is added to capacitor.plugins.json by cap sync; do not hand-edit generated registries.
    gradle = src[GRADLE]
    if len(re.findall(r'(?:applicationId|namespace)\s+"com\.dominoflashcoin\.app"', gradle)) != 2:
        raise ValueError("unexpected native Android identity")
    base_codes = re.findall(r'(?m)^(\s*versionCode )(\d+)$', gradle)
    if len(base_codes) != 1 or base_codes[0][1] not in ("35", "48"):
        raise ValueError("expected Z35 Library source or recovered R7 source")
    gradle = re.sub(r'(?m)^(\s*versionCode )\d+$', r'\g<1>49', gradle)
    gradle, replacements = re.subn(r'(?m)^(\s*versionName )"[^"]+"$', r'\g<1>"0.12Z.41"', gradle)
    if replacements != 1:
        raise ValueError("unexpected versionName")
    pattern = r"(?s)\ntry \{\s*def servicesJSON = file\('google-services\.json'\).*?\}\s*catch\(Exception e\) \{[^}]+\}\s*$"
    gradle, replacements = re.subn(pattern, lambda _: "\n" + LOCK_BLOCK, gradle)
    if replacements != 1:
        raise ValueError("unexpected existing Google Services integration; review manually")
    m = src[MANIFEST]
    m, changes = re.subn(r'android:allowBackup="(?:true|false)"', 'android:allowBackup="false"', m)
    if changes != 1:
        raise ValueError("Android backup behavior missing or ambiguous")
    if 'android:screenOrientation="sensorLandscape"' not in m:
        raise ValueError("expected R7-compatible sensorLandscape in source")
    if "android.permission.POST_NOTIFICATIONS" not in m:
        m = exactly(m, '<uses-permission android:name="android.permission.INTERNET" />',
            '<uses-permission android:name="android.permission.INTERNET" />\n'
            '    <uses-permission android:name="android.permission.POST_NOTIFICATIONS" />')
    if "com.google.firebase.messaging.default_notification_channel_id" not in m:
        m = exactly(m, '</application>',
            '    <meta-data android:name="com.google.firebase.messaging.default_notification_channel_id"\n'
            '            android:value="dfc_events" />\n    </application>')
    tree = ET.fromstring(m)
    assert len([e for e in tree.findall("uses-permission") if e.get(ANDROID+"name")=="android.permission.POST_NOTIFICATIONS"]) == 1
    assert tree.find("application").get(ANDROID+"allowBackup") == "false"
    assert any(e.get(ANDROID+"value")=="dfc_events" for e in tree.findall("./application/meta-data") if e.get(ANDROID+"name")=="com.google.firebase.messaging.default_notification_channel_id")
    has_installer = "DfcAndroid41" in src[ACTIVITY] and "showUpdater" in src[ACTIVITY]
    return {"package.json": js(pkg), "package-lock.json": js(lock), "capacitor.config.json": js(cap), GRADLE: gradle, MANIFEST: m}, has_installer

def main():
    p = argparse.ArgumentParser()
    mux=p.add_mutually_exclusive_group(required=True)
    mux.add_argument("--inspect-archive", type=Path)
    mux.add_argument("--apply-project", type=Path)
    a=p.parse_args()
    if a.inspect_archive:
        with ZipFile(a.inspect_archive) as archive:
            # Only six explicit source members. Never expand a whole archive.
            src = {n: archive.read(ROOT+n).decode("utf8") for n in SOURCES}
        files, installer = overlay(src)
        print("Archive accepted. Exact overlay files:", ", ".join(files))
    else:
        project = a.apply_project.resolve(strict=True)
        paths = {n: project/n for n in SOURCES}
        for pth in paths.values():
            if pth.resolve(strict=True) != pth or not pth.is_file():
                raise ValueError("refusing symlink or non-regular file")
        src = {n: f.read_text(encoding="utf8") for n,f in paths.items()}
        files, installer = overlay(src)  # validate all transformations before writing any
        for n,data in files.items():
            paths[n].write_text(data, encoding="utf8")
        print("Review overlay staged only in supplied project; no build, signing or deployment")
    print("Candidate: com.dominoflashcoin.app; versionCode 49; versionName 0.12Z.41; API 23/35.")
    print("Native installer markers present:", installer, "(marker detection does not prove R7 parity)")
    print("Original MainActivity sha256:", hashlib.sha256(src[ACTIVITY].encode()).hexdigest())

if __name__ == "__main__":
    main()
