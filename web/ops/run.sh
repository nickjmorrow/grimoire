#!/bin/zsh
# Launched by launchd on the server (com.nicholai.grimoire-web). Settings come from the gitignored .env
# beside the app; nothing machine-specific lives in the plist or this repo.
cd "${0:A:h}/.."
set -a; source ./.env; set +a
export GRIM_BIN="${GRIM_BIN:-$PWD/bin/grim}"
exec /opt/homebrew/bin/node src/server/main.ts
