#!/bin/sh
# Retakes docs/screenshots with made-up data. Takes about 90 seconds and shows the app's
# windows while it works; leave them uncovered. Use a Retina display for sharp pictures.
set -eu
cd "$(dirname "$0")/.."

swift build -c release
# The bare binary keeps its settings apart from the installed app's.
"$(swift build -c release --show-bin-path)/MacMotion" --snapshots "${1:-$PWD/docs/screenshots}"
