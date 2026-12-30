#!/bin/bash
# Builds "Personal Library.app" for this Mac, connected to the Supabase project in .env.
# From .env it takes only the project's address and publishable key. No storage key goes into the app.
set -euo pipefail
cd "$(dirname "$0")"
setting() { sed -n "s/^$1=//p" ../.env | tail -1 | tr -d '"'"'"' \r'; }
URL=$(setting SUPABASE_URL); KEY=$(setting SUPABASE_PUBLISHABLE_KEY)
[[ $URL == https://* && $KEY == sb_publishable_* ]] || { echo "Set SUPABASE_URL and SUPABASE_PUBLISHABLE_KEY in .env first."; exit 1; }
OUT=${APP_BUILD_DIR:-$(mktemp -d)}
xcodegen generate --quiet
xcodebuild -project PersonalLibraryMac.xcodeproj -scheme PersonalLibraryMac -configuration Release -destination "platform=macOS" \
  -derivedDataPath "$OUT" LIBRARY_CLOUD_URL="$URL" LIBRARY_CLOUD_KEY="$KEY" -quiet build
rm -rf "dist/Personal Library.app"; mkdir -p dist
ditto "$OUT/Build/Products/Release/Personal Library.app" "dist/Personal Library.app"
echo "mac/dist/Personal Library.app"
