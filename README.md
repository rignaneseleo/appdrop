# AppDrop

<img src="docs/drop.gif" width="760" alt="A plane flies past and drops an app, which opens a parachute and lands.">

Your coding agent builds an Android app, your phone installs it. No ADB, no VPN, no cable.

```
agent --(MCP or curl)--> your server --(push)--> your phone --> you approve --> installed
```

<img src="docs/screens.png" width="760" alt="Three screens. Radio hangs from a parachute, waiting for you. The phone asks whether to install it and lists its permissions. The panel of an installed app has Open, automatic updates, Share APK and Uninstall.">

- **Works anywhere.** The phone and the agent only need to reach your server over HTTPS.
- **You approve every new app**, after seeing who sent it and which permissions it wants.
- **Updates can be silent.** You decide for each app.
- **Any agent.** It is a standard MCP server, and plain `curl` works too.

This is an early version for one person with one phone, running Android 12 or later. You host the server yourself.

## Set up

About 5 minutes, once. You need an Android phone (12 or later) and an agent on a machine with a public address and Docker, such as a VPS.

1. **On your phone,** scan this or open the [latest release](https://github.com/rignaneseleo/appdrop/releases/latest/download/appdrop.apk). Install the app and open it. It asks for two permissions, then shows a short code.

   <img src="docs/app-qr.svg" width="180" alt="QR code to download appdrop.apk">

   It is also on [Google Play](https://play.google.com/store/apps/details?id=com.leorigna.appdrop), but that version asks you to confirm every update. The two are signed with different keys, so one can't be installed over the other. To switch, uninstall the first and set up your phone again.

2. **On your computer,** paste this to your agent with your code:

   ```
   Set up AppDrop on this machine, so you can install the Android apps you build on my phone. Follow https://raw.githubusercontent.com/rignaneseleo/appdrop/main/AGENT_SETUP.md. My phone code is XXXX-XXXX.
   ```

   Does that machine run `claude remote-control`? Then skip the computer: tap **Open in Claude** in AppDrop, choose the machine and send.

3. **Your phone buzzes:** tap **Connect**, then approve the test app. Done.

A domain is optional. No agent at hand? Clone the repository on the server and run `./install.sh --code XXXX-XXXX` yourself.

### More agents

[AGENT_SETUP.md](AGENT_SETUP.md) connects the agent that runs it. For others, open your server's address, sign in with `ADMIN_TOKEN` from `.env` and click **Add agent**. It gives you a `claude mcp add` command and a `curl` command.

### Your keys

Always sign builds of one app with the same key, or Android refuses the update. Debug builds do that by themselves as long as `~/.android/debug.keystore` stays the same on the build machine, so back it up.

## How installs work

1. **First install of an app:** you review it in AppDrop, then confirm Android's own dialog.
2. **Updates:** silent if you left "Install its next updates automatically" on. AppDrop asks again if an update wants new permissions or comes from another agent.
3. **Apps installed another way** (Play, ADB) need Android's dialog once more. After that, AppDrop is their installer.

The app keeps a history of every build and what happened to it. Tap an app in the list to open it, share it, uninstall it or change its automatic updates. **Share APK** sends the build as a file. It is there while the phone has that version installed, or while the build waits on the server.

Android decides whether an update can be silent. The app must target a recent SDK: 31 or later on Android 14, 33 or later on Android 15. If not, you get a notification to confirm.

### Google's developer verification

Google is [rolling this out worldwide from January 2027](https://developer.android.com/blog/posts/android-developer-verification-2027). Android will then block apps whose developer is not registered, probably including the ones your agent builds. You unlock them [once per phone](https://developer.android.com/developer-verification/guides/faq): turn on developer mode, allow apps from unverified developers, restart, and confirm after 24 hours. Do it before you need it.

## Push and the relay

A push wakes the phone when a build is ready. It needs a Firebase project, so by default your server uses a small public relay run by the author. It does two things:

- **Setup:** it passes your server's address and a one-time pairing code to the phone that shows your short code. The phone then asks you before it connects.
- **Push:** it tells your phone to check your server. It sees the phone's push token, your server's IP address and the time, never your apps.

It also answers **Try the demo** on the app's first screen: a pretend server at `/demo` with one small test app.

If the relay is down, the phone checks every 15 minutes, and whenever you open the app.

**To use your own Firebase project instead:**

1. Create a Firebase project and add an Android app with package `com.leorigna.appdrop`.
2. Set `GOOGLE_SERVICES_JSON` to the content of `google-services.json`.
3. In Firebase, open Project settings, Service accounts, Generate new private key. Set `FIREBASE_SERVICE_ACCOUNT_JSON` to the content of that file.
4. Restart the server. `jq -c . file.json` puts a file on one line for `.env`.

**To avoid the relay completely,** also set `RELAY_URL=off` and pair with the QR code on the server page. The app contacts the relay when it shows a code, so build it with your own relay to avoid that too: set `SERVE_RELAY=1` on a server that has Firebase, and build with `ORG_GRADLE_PROJECT_relayUrl=https://your.server`.

## Security

AppDrop can install software on your phone, so know what protects it:

- A server that answers your short code still needs your tap on **Connect**. Check that the address is yours. The relay is trusted at that moment, because it passes on the one-time pairing code.
- The phone keeps the auto-update choice, so the server cannot turn it on.
- The phone checks checksum, package, version, permissions and signing key of the download against what you approved.
- Tokens are stored hashed. Agent tokens can only upload and read their own releases. Revoke them from the phone or the server page.
- With auto-update on, whoever holds that agent's token and the app's signing key can update that app.

Found a hole? Please [report it privately](https://github.com/rignaneseleo/appdrop/security/advisories/new) instead of opening an issue.

## Deploy on Coolify

1. New resource, from this repository. Build pack **Dockerfile**, base directory `/server`, port `8000`.
2. Add a PostgreSQL database in the same project.
3. Set the variables:

   | Name | Value |
   | --- | --- |
   | `DATABASE_URL` | the internal URL of the database |
   | `PUBLIC_URL` | `https://drop.example.com`, the domain you gave the resource |
   | `ADMIN_TOKEN` | output of `openssl rand -hex 24` |
   | `MAX_APK_MB` | optional, 300 by default |
   | `FIREBASE_SERVICE_ACCOUNT_JSON`, `GOOGLE_SERVICES_JSON` | optional, see Push |

4. Add persistent storage mounted at `/data`.
5. Deploy. Migrations run at start. Run one instance only.

If a CDN sits in front, it must allow uploads as large as your APKs. Cloudflare's free plan stops at 100 MB.

## Develop

`server/` is FastAPI and Postgres. `app/` is a Flutter UI over a small Kotlin installer.

```sh
# Server tests need Postgres, by default at postgresql://appdrop:appdrop@localhost/appdrop_test.
# Set TEST_DATABASE_URL to use another one. The tests erase that database.
cd server && uv sync && uv run pytest

cd app && flutter analyze && flutter test
flutter build apk --release
```

The app has two versions: `github`, which `flutter build` makes by default, and `play` for Google Play. Google's rules limit `play`: you confirm every update, it cannot update AppDrop itself, and it only sees apps with a launcher icon. The two are signed with different keys, so uninstall one before you install the other.

`./release.sh "What changed"` builds both and uploads them: the APK to GitHub releases, the bundle to Google Play as a draft. The texts and pictures of the store page are in `store/`.

Release builds are signed with the key in `app/android/key.properties` (`storeFile`, `storePassword`, `keyAlias`, `keyPassword`). Without that file they stay unsigned and won't install. If you switch from the published APK to your own build, uninstall AppDrop first, because the keys differ. AppDrop can update itself: deploy its new APK like any other.

## License

[MIT](LICENSE). Icons by [Lucide](https://lucide.dev), under [their license](app/assets/icons/LICENSE). Fonts: [Bagel Fat One](app/assets/fonts/BagelFatOne-OFL.txt) (reduced to Latin letters) and [Figtree](app/assets/fonts/Figtree-OFL.txt), under the SIL Open Font License. The server's web pages use smaller copies of both, from `server/appdrop/static`.
