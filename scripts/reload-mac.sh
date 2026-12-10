#!/bin/sh
# Builds a Release Mac app and installs it into ~/Applications without quitting anything (see build-mac.sh): a running
# Grimoire loads the new build by itself once nothing is unsaved and it isn't being used. Usage: scripts/reload-mac.sh
exec "$(dirname "$0")/build-mac.sh" Release
