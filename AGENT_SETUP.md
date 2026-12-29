# Set up AppDrop, for agents

You are setting up AppDrop so that you can install the Android apps you build on the user's phone. The user started this from their phone or from the README. Do the steps yourself and only ask for what is marked **Ask**.

You need the **phone code**: 8 characters like `K7PM-42MX`, shown by the AppDrop app. If you don't have it, tell the user to install the app from https://github.com/rignaneseleo/appdrop/releases/latest/download/appdrop.apk, open it, and give you the code. A code lasts one hour.

## 1. Check that this machine fits

The phone must reach this machine from anywhere, so it needs a public IPv4 address and Docker with the Compose plugin. A VPS fits. A laptop, a cloud coding sandbox or a machine behind a home router does not: stop, say so, and suggest a VPS.

```sh
docker compose version                          # missing? Ask before installing Docker
curl -4fsS https://api.ipify.org; echo; ip -4 addr show scope global   # is the public address on this machine?
ss -Hltnp 'sport = :80 or sport = :443'         # is there a web server already?
```

Some providers map the public address, so it may not appear on an interface. That alone is fine.

## 2. Get the code

```sh
git clone https://github.com/rignaneseleo/appdrop ~/appdrop && cd ~/appdrop
```

If the folder exists, run `git pull` there instead.

## 3. Install

Choose one. Every command is safe to run again.

- **Ports 80 and 443 are free, no domain:** `./install.sh --code CODE`
- **Ports 80 and 443 are free, and the user has a domain that points here:** `./install.sh --code CODE --domain drop.example.com`
- **A web server or Coolify already uses the ports:** this needs a domain. **Ask** which one to use, and before changing the web server's configuration. Route it to `127.0.0.1:8000`, allow uploads of 300 MB, then run `./install.sh --code CODE --domain drop.example.com --proxy`

A firewall must let ports 80 and 443 in. **Ask** before opening them.

The script takes a few minutes. It starts the server, connects Claude Code on this machine, then waits for the phone. When it prints "Tap Connect on the phone", tell the user to do that. Then it sends a small test app, which the user approves on the phone. If your tool stops commands after a few minutes, run it in the background and read its output.

Do not print the content of `.env`: it holds the admin token.

## 4. Finish

Tell the user the server address and that the setup is done. The MCP server appears in new sessions, so suggest starting one. If you are not Claude Code, the script prints how to connect you.

Sign every build of one app with the same key. Debug builds do that as long as `~/.android/debug.keystore` stays the same, so tell the user to back it up.

## If something fails

- **"No phone is showing this code":** the code expired or has a typo. Ask for the one on the phone now and run the script again.
- **HTTPS does not answer:** check the firewall, including the one in the provider's web console, and the domain's DNS. `docker compose logs caddy` says why the certificate failed.
- **Android refuses an app from an unverified developer:** see "Google's developer verification" in the README.
