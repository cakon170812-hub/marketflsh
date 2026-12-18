set -eu
sdk="$ANDROID_HOME/platforms/android-35/android.jar"
bt="$ANDROID_HOME/build-tools/35.0.1"
mkdir -p compile out
# Android runtime supplies Capacitor and AndroidX from the signed base. Only build the activity.
cat > BridgeActivity.java <<'JAVA'
package com.getcapacitor;
public class BridgeActivity extends android.app.Activity {
 public Bridge getBridge(){throw new UnsupportedOperationException();}
 public static class Dummy {}
}
JAVA
cat > Bridge.java <<'JAVA'
package com.getcapacitor;
public class Bridge { public android.webkit.WebView getWebView(){throw new UnsupportedOperationException();} }
JAVA
cat > FileProvider.java <<'JAVA'
package androidx.core.content;
public class FileProvider { public static android.net.Uri getUriForFile(android.content.Context c,String a,java.io.File f){throw new UnsupportedOperationException();} }
JAVA
javac -encoding UTF-8 -source 8 -target 8 -classpath "$sdk" -d compile Bridge.java BridgeActivity.java FileProvider.java installer41/MainActivity.java
"$bt/d8" --min-api 23 --lib "$sdk" --classpath compile --output out compile/com/dominoflashcoin/app/*.class
"$bt/dexdump" out/classes.dex | grep 'Class descriptor'
sha256sum out/classes.dex
base64 -w 1024 out/classes.dex | sed 's/^/DEX41=/'
