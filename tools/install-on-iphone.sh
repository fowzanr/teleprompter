#!/bin/bash
# Puts the current code on the iPhone, and hands the same code to the automatic renewal,
# so a renewal can never bring back an older version. Use this for every install.
set -e
cd "$(dirname "$0")/.."
target="$HOME/Library/Application Support/TeleprompterRenewal"
mkdir -p "$target/source"
rsync -a --delete Teleprompter Teleprompter.xcodeproj "$target/source/"
cp tools/renew.sh "$target/renew.sh"
chmod +x "$target/renew.sh"
exec "$target/renew.sh" --force
