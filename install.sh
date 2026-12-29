#!/bin/sh
# Sets up AppDrop on this machine, connects the phone and Claude Code. Safe to run again.
#
#   ./install.sh --code K7PM-42MX [--domain drop.example.com] [--proxy] [--name "Claude on my VPS"]
#
#   --code    the code shown by the AppDrop app on the phone
#   --domain  a domain that points here. Without it, the public IP address is used.
#   --proxy   a reverse proxy already serves the domain here and sends it to 127.0.0.1:8000
#   --name    how the phone calls this agent
set -eu
cd "$(dirname "$0")"

code='' domain='' proxy='' name="Claude on $(hostname | cut -d. -f1)"
while [ $# -gt 0 ]; do
  case "$1" in
    --code) code="${2:?}"; shift 2 ;;
    --domain) domain="${2:?}"; shift 2 ;;
    --name) name="${2:?}"; shift 2 ;;
    --proxy) proxy=1; shift ;;
    *) echo "Unknown option: $1" >&2; exit 2 ;;
  esac
done
say() { printf '\n== %s\n' "$1"; }
fail() { printf '\nSTOPPED: %s\n' "$1" >&2; exit 1; }

command -v docker >/dev/null || fail 'Docker is not installed. See https://docs.docker.com/engine/install/'
docker compose version >/dev/null 2>&1 || fail 'Docker Compose is missing: install the docker-compose-plugin package.'
docker info >/dev/null 2>&1 || fail 'Docker is not running, or this user may not use it.'

if [ -f .env ]; then
  say 'Keeping the settings in .env'
  [ -z "$domain" ] || grep -qx "DOMAIN=$domain" .env || fail "$PWD/.env has another DOMAIN. Change it there, then run this again."
else
  # Before writing any settings, so a second try with other options starts clean.
  if [ -z "$proxy" ] && command -v ss >/dev/null && [ -n "$(ss -Hltn 'sport = :80 or sport = :443')" ]; then
    fail 'Another program uses port 80 or 443, probably a web server. Send a domain from it to 127.0.0.1:8000, then run this again with --domain and --proxy.'
  fi
  profile=classic
  if [ -z "$domain" ]; then
    [ -z "$proxy" ] || fail '--proxy needs --domain'
    domain=$(curl -4fsS --max-time 10 https://api.ipify.org) || fail 'Could not find the public IP address. Use --domain.'
    profile=shortlived
  fi
  random() { od -An -N24 -tx1 /dev/urandom | tr -d ' \n'; }
  (
    umask 077
    {
      echo "DOMAIN=$domain"
      echo "ACME_PROFILE=$profile"
      echo "ADMIN_TOKEN=$(random)"
      echo "POSTGRES_PASSWORD=$(random)"
      [ -n "$proxy" ] || echo 'COMPOSE_PROFILES=https'
    } > .env
  )
fi
domain=$(sed -n 's/^DOMAIN=//p' .env)

say "Starting the server for https://$domain"
docker compose up -d --build --quiet-pull

say 'Waiting for HTTPS'
tries=0
until curl -fsS --max-time 5 "https://$domain/healthz" >/dev/null 2>&1; do
  tries=$((tries + 1))
  if [ $tries -ge 40 ]; then
    docker compose logs --tail 15 >&2
    fail "https://$domain does not answer. Ports 80 and 443 must be open to the internet, and a domain must point here."
  fi
  sleep 3
done
echo 'OK'

run() { docker compose exec -T server python -m appdrop.cli "$@"; }

say 'Connecting Claude Code'
rule='After building an Android app I should try, deliver it with the appdrop MCP server: call deploy_apk, run the command it returns, then call get_deploy_status. Keep the same signing key for each app and never lower versionCode.'
if ! command -v claude >/dev/null; then
  echo "Claude Code is not on this machine. For another agent, get a token with:"
  echo "  cd $PWD && docker compose exec server python -m appdrop.cli agent 'NAME'"
  echo "MCP server: https://$domain/mcp/ with the header Authorization: Bearer TOKEN"
  run agent "$name" >/dev/null
elif claude mcp get appdrop >/dev/null 2>&1; then
  echo 'Already connected.'
else
  token=$(run agent "$name")
  claude mcp add --scope user --transport http appdrop "https://$domain/mcp/" --header "Authorization: Bearer $token" >/dev/null
  mkdir -p "$HOME/.claude"
  grep -qsF 'appdrop MCP server' "$HOME/.claude/CLAUDE.md" || printf '\n%s\n' "$rule" >> "$HOME/.claude/CLAUDE.md"
  echo 'Added the appdrop MCP server and one rule in ~/.claude/CLAUDE.md. New sessions use them.'
fi

if [ -z "$code" ]; then
  say 'Server ready. To connect the phone, run this again with --code and the code it shows.'
  exit 0
fi
say 'Connecting the phone'
run connect "$code"
say 'Sending a test app'
run demo "$name"
say 'Done'
