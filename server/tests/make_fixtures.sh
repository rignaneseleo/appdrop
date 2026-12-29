#!/bin/sh
# Rebuilds tests/fixtures. Needs the Android SDK (platform 36, build-tools 36.0.0) and a JDK.
set -eu
out="$(cd "$(dirname "$0")" && pwd)/fixtures"
tools="${ANDROID_HOME:?}/build-tools/36.0.0"
work="$(mktemp -d)"
cd "$work"
for key in one two; do
  keytool -genkeypair -keystore $key.jks -storepass testtest -alias a -keyalg RSA -keysize 2048 -validity 20000 -dname CN=$key
done
internet='<uses-permission android:name="android.permission.INTERNET"/>'
# Android adds READ_EXTERNAL_STORAGE and media permissions to this by itself.
storage='<uses-permission android:name="android.permission.WRITE_EXTERNAL_STORAGE"/>'
sdk23='<uses-permission-sdk-23 android:name="android.permission.VIBRATE"/>'
camera='<uses-permission android:name="android.permission.CAMERA"/>'
make() { # file, versionCode, permissions, key
  cat > AndroidManifest.xml <<XML
<manifest xmlns:android="http://schemas.android.com/apk/res/android" package="com.example.demo"
  android:versionCode="$2" android:versionName="1.$2">
  <uses-sdk android:minSdkVersion="26" android:targetSdkVersion="34"/>$3
  <application android:label="Demo" android:hasCode="false"/>
</manifest>
XML
  "$tools/aapt2" link --manifest AndroidManifest.xml -I "$ANDROID_HOME/platforms/android-36/android.jar" -o raw.apk
  "$tools/zipalign" -f 4 raw.apk aligned.apk
  "$tools/apksigner" sign --ks "$4.jks" --ks-pass pass:testtest --v4-signing-enabled false --out "$out/$1.apk" aligned.apk
}
make demo-v1 1 "$internet" one
make demo-v2 2 "$internet" one
make demo-v3-camera 3 "$internet$camera" one
make demo-v4-otherkey 4 "$internet" two
make demo-v5-implied 5 "$internet$storage$sdk23" one
cp aligned.apk "$out/unsigned.apk"
