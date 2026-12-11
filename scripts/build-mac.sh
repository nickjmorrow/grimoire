#!/bin/sh
# Generates the Xcode project and builds the Mac app into App/build.noindex. Usage: scripts/build-mac.sh [Debug|Release]
# A Release build is then installed into ~/Applications with SharedUI's install-mac-app: with Grimoire running, it is
# staged beside it and the app loads it by itself (LiveReload) once no typing is unsaved and it isn't being used, saving
# first exactly as a quit does; with none running it is installed at once. Nothing is quit. GRIMOIRE_INSTALL=0 (or CI)
# builds only. With tracked files changed it builds but doesn't install, unless GRIMOIRE_INSTALL_DIRTY=1.
set -e
cd "$(dirname "$0")/../App"
../scripts/generate-project.sh --quiet
CONFIG="${1:-Debug}"
mkdir -p build.noindex
xcodebuild -project Grimoire.xcodeproj -scheme Grimoire -configuration "$CONFIG" -destination 'platform=macOS' \
  -derivedDataPath build.noindex CODE_SIGNING_ALLOWED=YES build 2>&1 | tee build.noindex/last-build.log | grep -E "error:|warning: unre|BUILD|\*\* " | head -40
app="$(pwd)/build.noindex/Build/Products/$CONFIG/Grimoire.app"
grep -q "BUILD SUCCEEDED" build.noindex/last-build.log || { echo "build failed; nothing installed"; exit 1; }
echo "app: $app"
if [ "$CONFIG" = Release ] && [ "${GRIMOIRE_INSTALL:-1}" != 0 ] && [ -z "$CI" ]; then
  # Only committed code reaches the installed app: a build with tracked files changed is left unstaged.
  if [ -n "$(git status --porcelain --untracked-files=no)" ] && [ "${GRIMOIRE_INSTALL_DIRTY:-0}" != 1 ]; then
    echo "not installed: tracked files have uncommitted changes (commit them, build from a clean worktree, or set GRIMOIRE_INSTALL_DIRTY=1)"
    exit 1
  fi
  build.noindex/SourcePackages/checkouts/shared-ui/scripts/install-mac-app "$app" "$HOME/Applications/Grimoire.app"
fi
