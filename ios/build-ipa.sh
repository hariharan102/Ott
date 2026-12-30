#!/bin/bash
# Builds "Personal Library.ipa" for LiveContainer, which signs it on the iPhone.
# From .env it takes only the Supabase address and publishable key. No storage key goes into the app.
set -euo pipefail
cd "$(dirname "$0")"
setting() { sed -n "s/^$1=//p" ../.env | tail -1 | tr -d '"'"'"' \r'; }
URL=$(setting SUPABASE_URL); KEY=$(setting SUPABASE_PUBLISHABLE_KEY)
[[ $URL == https://* && $KEY == sb_publishable_* ]] || { echo "Set SUPABASE_URL and SUPABASE_PUBLISHABLE_KEY in .env first."; exit 1; }
OUT=${IPA_BUILD_DIR:-$(mktemp -d)}
xcodegen generate --quiet
xcodebuild -project PersonalLibrary.xcodeproj -scheme PersonalLibrary -configuration Release -destination "generic/platform=iOS" \
  -derivedDataPath "$OUT/build" CODE_SIGNING_ALLOWED=NO LIBRARY_CLOUD_URL="$URL" LIBRARY_CLOUD_KEY="$KEY" -quiet build
rm -rf "$OUT/ipa"; mkdir -p "$OUT/ipa/Payload" dist
cp -R "$OUT/build/Build/Products/Release-iphoneos/PersonalLibrary.app" "$OUT/ipa/Payload/"
rm -f "dist/Personal Library.ipa"
(cd "$OUT/ipa" && zip -qry - Payload) > "dist/Personal Library.ipa"
echo "ios/dist/Personal Library.ipa"
