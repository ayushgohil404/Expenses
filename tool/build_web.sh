#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
python3 tool/pages.py
flutter build web --release --no-pub --no-wasm-dry-run
mkdir -p hosting/public
rsync -a --delete build/web/ hosting/public/
./tool/sync_runtime.sh
