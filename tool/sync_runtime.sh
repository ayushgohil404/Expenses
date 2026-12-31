#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
test -s hosting/public/main.dart.js
mkdir -p hosting/runtime
rsync -a --delete --exclude '.*' --exclude '*.map' --exclude '*.symbols' --exclude 'skwasm*' --exclude '/assets/assets/' --exclude '/assets/docs/' hosting/public/assets hosting/public/canvaskit hosting/public/index.html hosting/public/*.js hosting/public/version.json hosting/runtime/
