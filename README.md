# AppDrop

Your coding agent builds an Android app, your phone installs it. No ADB, no VPN, no cable.

```
agent --(MCP or curl)--> your server --(push)--> your phone --> you approve --> installed
```

<img src="docs/consent.png" width="360" alt="The phone asks whether to install Demo, sent by Claude on my VPS. It lists the permissions and has a switch to install the next updates automatically.">

- **Works anywhere.** The phone and the agent only need to reach your server over HTTPS.
- **You approve every new app**, after seeing who sent it and which permissions it wants.
- **Updates can be silent.** You decide for each app.
- **Any agent.** It is a standard MCP server, and plain `curl` works too.

This is an early version for one person with one phone, running Android 12 or later. You host the server yourself.

## Set up

You need a server with Docker and a domain that points to it. About 15 minutes, once.

### 1. Server

```sh
git clone https://github.com/rignaneseleo/appdrop && cd appdrop
cp .env.example .env    # fill in the domain and the two secrets
docker compose --profile https up -d --build
```

The `https` profile runs Caddy, which needs ports 80 and 443. If you already have a reverse proxy, leave out `--profile https` and send your domain to `127.0.0.1:8000`. HTTPS is required.

On Coolify, see [below](#deploy-on-coolify).

### 2. Phone

1. Download `appdrop.apk` from the [latest release](https://github.com/rignaneseleo/appdrop/releases/latest), or [build it](#develop).
2. Open your domain on a computer, sign in with `ADMIN_TOKEN` and upload that APK.
3. Click **Pair a phone** and scan the QR code. The page it opens installs the app, then pairs it.
4. In the app, allow installs and notifications.

### 3. Agent

Click **Add agent** on the server page. It gives you a `claude mcp add` command and a line for CLAUDE.md. For other agents, use the same URL and `Authorization` header in their MCP settings, or the `curl` command shown there.

Always sign builds of one app with the same key, or Android refuses the update. Debug builds do that by themselves as long as `~/.android/debug.keystore` stays the same on the build machine, so back it up.

## How installs work

1. **First install of an app:** you review it in AppDrop, then confirm Android's own dialog.
2. **Updates:** silent if you left "Install its next updates automatically" on. AppDrop asks again if an update wants new permissions or comes from another agent.
3. **Apps installed another way** (Play, ADB) need Android's dialog once more. After that, AppDrop is their installer.

The app keeps a history of every build and what happened to it. The share button sends an APK as a file. It is there while the phone has that version installed, or while the build waits on the server.

Android decides whether an update can be silent. The app must target a recent SDK: 31 or later on Android 14, 33 or later on Android 15. If not, you get a notification to confirm.

Google is also rolling out [developer verification](https://developer.android.com/developer-verification/guides/faq), which will limit installs of apps from unregistered developers, AppDrop included. Expect a one-time setup on the phone, or register your apps with a free limited distribution account.

## Push

Without Firebase the phone checks about every 15 minutes, and whenever you open the app. For instant delivery:

1. Create a Firebase project and add an Android app with package `com.leorigna.appdrop`.
2. Set `GOOGLE_SERVICES_JSON` to the content of `google-services.json`.
3. In Firebase, open Project settings, Service accounts, Generate new private key. Set `FIREBASE_SERVICE_ACCOUNT_JSON` to the content of that file.
4. Restart the server, then open the app once. You don't need to build the app again.

`jq -c . file.json` puts a file on one line for `.env`.

## Security

AppDrop can install software on your phone, so know what protects it:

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

Release builds are signed with the key in `app/android/key.properties` (`storeFile`, `storePassword`, `keyAlias`, `keyPassword`). Without that file they stay unsigned and won't install. If you switch from the published APK to your own build, uninstall AppDrop first, because the keys differ. AppDrop can update itself: deploy its new APK like any other.

## License

[MIT](LICENSE). Icons by [Lucide](https://lucide.dev), under [their license](app/assets/icons/LICENSE).
