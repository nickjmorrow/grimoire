#!/bin/zsh
# Run on your Mac: check, build, copy the app and this checkout's grim to the server, (re)start the service.
# The server is the ssh host in GRIMOIRE_WEB_DEPLOY_HOST (.env). The app lands in ~/Projects/grimoire-web there.
# First run also installs the launchd agent and the two Tailscale routes: the enrollment page on the private
# network only (serve), and the app on the public internet (Funnel). Pass --no-publish to skip the routes.
set -euo pipefail
cd "${0:A:h}/.."
set -a; source ./.env; set +a
host=${GRIMOIRE_WEB_DEPLOY_HOST:?set GRIMOIRE_WEB_DEPLOY_HOST in .env}
publish=1; [[ "${1:-}" == "--no-publish" ]] && publish=0

swift build -c release --product grim --package-path ../CLI
scripts/check
mkdir -p bin && cp ../CLI/.build/release/grim bin/grim
rsync -az --delete --exclude node_modules --exclude .git --exclude test-results ./ "${host}:Projects/grimoire-web/"
ssh "$host" 'zsh -lc "
  set -e
  export PATH=/opt/homebrew/bin:\$PATH
  cd ~/Projects/grimoire-web && chmod 600 .env && pnpm install --prod --frozen-lockfile >/dev/null
  plist=~/Library/LaunchAgents/com.nicholai.grimoire-web.plist
  rendered=\$(mktemp)
  sed \"s|__HOME__|\$HOME|g\" ops/com.nicholai.grimoire-web.plist > \$rendered
  if ! cmp -s \$rendered \$plist; then
    launchctl bootout gui/\$(id -u)/com.nicholai.grimoire-web 2>/dev/null || true
    cp \$rendered \$plist
    launchctl bootstrap gui/\$(id -u) \$plist
  else
    launchctl kickstart -k gui/\$(id -u)/com.nicholai.grimoire-web
  fi
  rm -f \$rendered
"'
sleep 3
ssh "$host" "curl -sf http://127.0.0.1:${PORT:-8795}/api/auth/session >/dev/null && curl -sf http://127.0.0.1:${ENROLL_PORT:-8796}/enroll/passkeys >/dev/null && echo 'grimoire-web is up on the server' || (tail -20 ~/Library/Logs/grimoire-web.log; exit 1)"
if (( publish )); then
  ssh "$host" "zsh -lc '
    ts=/Applications/Tailscale.app/Contents/MacOS/Tailscale
    \$ts serve status | grep -q \":${GRIMOIRE_WEB_ENROLL_SERVE_PORT}\" || \$ts serve --bg --https=${GRIMOIRE_WEB_ENROLL_SERVE_PORT} http://127.0.0.1:${ENROLL_PORT:-8796} >/dev/null
    \$ts funnel status | grep -q \":${GRIMOIRE_WEB_FUNNEL_PORT} (Funnel on)\" || \$ts funnel --bg --https=${GRIMOIRE_WEB_FUNNEL_PORT} http://127.0.0.1:${PORT:-8795} >/dev/null
  '"
  echo "published: app on :${GRIMOIRE_WEB_FUNNEL_PORT} (public), passkey page on :${GRIMOIRE_WEB_ENROLL_SERVE_PORT} (private network)"
fi
