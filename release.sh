#!/bin/sh
# Builds one version for both places and uploads it: the APK to GitHub releases, the bundle to Google Play.
#
#   ./release.sh "What changed"           Play gets a draft, which nobody sees until you send it
#   ./release.sh --publish "What changed"  Play also sends it for review and then to everyone
#
# With PLAY_TRACK=internal it goes to the invited testers (at most 100) instead of the public track.
#
# Raise the version in app/pubspec.yaml first. Needs Flutter, uv, gh, app/android/key.properties and
# PLAY_CONSOLE_SERVICE_ACCOUNT, the JSON key of a service account that may release the app.
set -eu
cd "$(dirname "$0")"

status=draft
[ "${1:-}" != --publish ] || { status=completed; shift; }
notes="${1:?Say what changed}"
repo="${GITHUB_RELEASE_REPO:-rignaneseleo/appdrop}"
version="$(sed -n 's/^version: \(.*\)+.*/\1/p' app/pubspec.yaml)"
: "${PLAY_CONSOLE_SERVICE_ACCOUNT:?}"
[ -f app/android/key.properties ] || { echo 'app/android/key.properties is missing' >&2; exit 1; }
if gh release view "v$version" --repo "$repo" >/dev/null 2>&1; then
  echo "v$version is already on GitHub. Raise the version in app/pubspec.yaml." >&2
  exit 1
fi

out=app/build/app/outputs
(cd app && flutter build apk --release --flavor github && flutter build appbundle --release --flavor play)
# The README and its QR code link to exactly this name.
cp "$out/flutter-apk/app-github-release.apk" "$out/appdrop.apk"

# Play first: it checks the version code, and a draft there can be replaced. A GitHub release is public at once.
uv run --script play_upload.py release "$out/bundle/playRelease/app-play-release.aab" "${PLAY_TRACK:-production}" "$status" "$notes"
gh release create "v$version" "$out/appdrop.apk" --repo "$repo" --title "AppDrop $version" --notes "$notes"
