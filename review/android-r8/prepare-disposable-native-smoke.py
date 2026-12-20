#!/usr/bin/env python3
"""Prepare a completely disposable R7-shaped Android Review project.
This script never reads credentials, never extracts unknown ZIP entries, never
downloads or signs an APK, and disables creation of release Gradle variants.
"""
import argparse
import hashlib
import re
import stat
from pathlib import Path
from zipfile import ZipFile

ROOT="DFC_Z40_ANDROID/"
ZIP_SHA256="9b43d177fb6d0a8db4e2ef5ad6431fa6f7091b2ed360d23eb7da68404df9adc9"
JAVA_GIT_BLOB="efca2c69ee1289a2ae61ead39c3c659ea2b281f6"
MAIN="android/app/src/main/java/com/dominoflashcoin/app/MainActivity.java"
TEST="android/app/src/androidTest/java/com/dominoflashcoin/app/R8NativeSmokeTest.java"
EXACT={
 "package.json","package-lock.json","capacitor.config.json",
 "android/build.gradle","android/settings.gradle","android/variables.gradle",
 "android/gradlew","android/gradlew.bat","android/gradle/wrapper/gradle-wrapper.jar",
 "android/gradle/wrapper/gradle-wrapper.properties","android/app/build.gradle","android/app/proguard-rules.pro",
 "android/app/src/main/AndroidManifest.xml",
}
RES=re.compile(r"android/app/src/main/res/(?:drawable|mipmap|layout|values|xml)(?:-[a-zA-Z0-9-]+)?/[a-z0-9_]+\.(?:xml|png|webp|jpg)\Z")
OFFLINE_PAGE="""<!doctype html><meta charset=utf-8>
<meta http-equiv="Content-Security-Policy" content="default-src 'none';script-src 'self' 'unsafe-inline';connect-src 'none';img-src 'none';form-action 'none'">
<title>Disposable Android smoke only</title><h1 id="dfc-smoke">Disposable Android smoke only</h1>
"""
def exact(text,old,new):
    if text.count(old)!=1: raise ValueError("Unexpected verified-source context: "+old)
    return text.replace(old,new,1)

def select(archive):
    chosen={}
    with ZipFile(archive) as z:
        for m in z.infolist():
            if not m.filename.startswith(ROOT): continue
            rel=m.filename[len(ROOT):]
            if rel not in EXACT and not RES.fullmatch(rel): continue
            if m.is_dir() or stat.S_ISLNK(m.external_attr >> 16) or rel in chosen or m.file_size>20_000_000:
                raise ValueError("Unexpected allowlisted entry metadata")
            chosen[rel]=z.read(m)
    if not EXACT.issubset(chosen) or "android/app/src/main/res/xml/file_paths.xml" not in chosen:
        raise ValueError("Missing allowlisted source path")
    return chosen

def attach_activity(selected,java):
    git=hashlib.sha1(("blob "+str(len(java))+"\0").encode()+java).hexdigest()
    if git!=JAVA_GIT_BLOB: raise ValueError("Expected pinned public MainActivity blob")
    if b"DfcAndroid41" not in java or b"showUpdater" not in java:
        raise ValueError("Pinned activity lacks installer contract")
    selected[MAIN]=java
    man="android/app/src/main/AndroidManifest.xml"
    manifest=selected[man].decode()
    manifest=exact(manifest,'android:allowBackup="true"','android:allowBackup="false"')
    if "android.permission.REQUEST_INSTALL_PACKAGES" not in manifest:
        manifest=exact(manifest,'<uses-permission android:name="android.permission.INTERNET" />',
             '<uses-permission android:name="android.permission.INTERNET" />\n    <uses-permission android:name="android.permission.REQUEST_INSTALL_PACKAGES" />')
    selected[man]=manifest.encode()
    f="android/app/build.gradle"
    gradle=selected[f].decode()
    gradle=exact(gradle,"versionCode 40","versionCode 48")
    gradle=exact(gradle,'versionName "0.12Z.40"','versionName "0.12Z.41"')
    gradle=exact(gradle,"apply plugin: 'com.android.application'",
       "apply plugin: 'com.android.application'\n"
       "// Disposable test project only. No release variant or production APK can be created here.\n"
       "androidComponents { beforeVariants(selector().withBuildType('release')) { variant -> variant.enable = false } }")
    selected[f]=gradle.encode()
    # Do not copy archived gradle.properties/cached config; AndroidX is all this scratch build requests.
    selected["android/gradle.properties"]=b"android.useAndroidX=true\n"
    selected["www/index.html"]=OFFLINE_PAGE.encode()
    return selected

def main():
    p=argparse.ArgumentParser()
    p.add_argument("archive",type=Path)
    p.add_argument("--main-activity",required=True,type=Path)
    p.add_argument("--prepare",type=Path,help="A new disposable destination; omit to verify in memory only")
    p.add_argument("--smoke-test",type=Path)
    a=p.parse_args()
    with a.archive.open("rb") as stream:
        if hashlib.file_digest(stream,"sha256").hexdigest()!=ZIP_SHA256: raise ValueError("Wrong Library archive")
    files=attach_activity(select(a.archive),a.main_activity.read_bytes())
    if a.smoke_test:
        test=a.smoke_test.read_bytes()
        if not test.startswith(b"package com.dominoflashcoin.app;"): raise ValueError("Invalid explicit smoke-test source")
        files[TEST]=test
    if a.prepare:
        dest=a.prepare.absolute()
        # A never-before-used directory; no overwrites, symlink targets or subsequent traversal.
        if dest.parent.resolve(strict=True)!=dest.parent: raise ValueError("Destination parent must be canonical")
        dest.mkdir()
        for name,data in sorted(files.items()):
            path=dest/name
            path.parent.mkdir(parents=True,exist_ok=True)
            with path.open("xb") as stream: stream.write(data)
            if name=="android/gradlew": path.chmod(0o700)
        print("Prepared only the new disposable directory. No release variant, no signing or publishing.")
    else:
        print("Verified archive and pinned Java in memory; no files written.")
    print("Source/manifest/build entries:",len(files))

if __name__=="__main__":main()
