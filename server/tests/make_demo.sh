#!/bin/sh
# Rebuilds appdrop/demo.apk, the test app that ends the setup. Needs the Android SDK and a JDK.
# The key is thrown away, because this app never gets updates.
set -eu
out="$(cd "$(dirname "$0")/.." && pwd)/appdrop/demo.apk"
tools="${ANDROID_HOME:?}/build-tools/36.0.0"
jar="$ANDROID_HOME/platforms/android-36/android.jar"
work="$(mktemp -d)"
cd "$work"
cat > AndroidManifest.xml <<XML
<manifest xmlns:android="http://schemas.android.com/apk/res/android" package="com.leorigna.appdrop.demo"
  android:versionCode="1" android:versionName="1.0">
  <uses-sdk android:minSdkVersion="31" android:targetSdkVersion="36"/>
  <application android:label="AppDrop test" android:icon="@drawable/icon" android:theme="@android:style/Theme.DeviceDefault.NoActionBar">
    <activity android:name=".Main" android:exported="true">
      <intent-filter>
        <action android:name="android.intent.action.MAIN"/><category android:name="android.intent.category.LAUNCHER"/>
      </intent-filter>
    </activity>
  </application>
</manifest>
XML
mkdir -p res/drawable res/values
cat > res/values/colors.xml <<'XML'
<resources><color name="sky">#1F5BE8</color><color name="check">#FFC531</color></resources>
XML
cat > res/drawable/check.xml <<'XML'
<vector xmlns:android="http://schemas.android.com/apk/res/android"
  android:width="108dp" android:height="108dp" android:viewportWidth="108" android:viewportHeight="108">
  <path android:pathData="M36,56l13,13l25,-29" android:strokeColor="@color/check" android:strokeWidth="10"
    android:strokeLineCap="round" android:strokeLineJoin="round"/>
</vector>
XML
cat > res/drawable/icon.xml <<'XML'
<adaptive-icon xmlns:android="http://schemas.android.com/apk/res/android">
  <background android:drawable="@color/sky"/><foreground android:drawable="@drawable/check"/>
</adaptive-icon>
XML
"$tools/aapt2" compile --dir res -o res.zip
cat > Main.java <<'JAVA'
package com.leorigna.appdrop.demo;

public class Main extends android.app.Activity {
    @Override
    protected void onCreate(android.os.Bundle state) {
        super.onCreate(state);
        android.widget.TextView text = new android.widget.TextView(this);
        text.setText("It works.\n\nYour agent can now send apps to this phone. You can uninstall this one.");
        text.setTextSize(24);
        text.setTextColor(0xFFFFFFFF);
        text.setBackgroundColor(0xFF1F5BE8);
        text.setGravity(android.view.Gravity.CENTER);
        text.setPadding(64, 64, 64, 64);
        setContentView(text);
    }
}
JAVA
javac -source 11 -target 11 -classpath "$jar" -d classes Main.java
"$tools/d8" --release --min-api 31 --lib "$jar" --output . classes/com/leorigna/appdrop/demo/Main.class
"$tools/aapt2" link --manifest AndroidManifest.xml -I "$jar" -o raw.apk res.zip
zip -q raw.apk classes.dex
"$tools/zipalign" -f 4 raw.apk aligned.apk
keytool -genkeypair -keystore k.jks -storepass testtest -alias a -keyalg RSA -keysize 2048 -validity 20000 -dname CN=AppDropTest
"$tools/apksigner" sign --ks k.jks --ks-pass pass:testtest --v4-signing-enabled false --out "$out" aligned.apk
