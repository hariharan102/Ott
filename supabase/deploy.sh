#!/bin/bash
# Switches on the library's cloud part in the Supabase project from .env. Run it yourself: it opens Supabase's own sign-in in the browser.
# It gives the project four Backblaze values and the list of accounts allowed in. No other key is sent.
set -euo pipefail
cd "$(dirname "$0")/.."
setting() { sed -n "s/^$1=//p" .env | tail -1 | tr -d '"'"'"' \r'; }
URL=$(setting SUPABASE_URL); REF=$(sed -E 's#^https://([a-z0-9]+)\.supabase\.co/?$#\1#' <<<"$URL")
[[ $REF =~ ^[a-z0-9]+$ ]] || { echo "SUPABASE_URL in .env is not a Supabase project address."; exit 1; }
supabase() { npx --yes supabase@3 "$@"; }

echo "1 of 4  Finding your library account"
USERS=$(node --env-file=.env -e '
  const answer = await fetch(process.env.SUPABASE_URL + "/auth/v1/admin/users?per_page=1000", { headers: { apikey: process.env.SUPABASE_SECRET_KEY } });
  const { users } = await answer.json(); if (!users?.length) throw new Error("No account was found.");
  // The person whose films are already there, or the only account there is.
  const { connect } = await import("./backblaze.mjs"); const files = await (await connect()).list("personal-library/");
  const owners = users.filter(user => files.some(file => file.key.startsWith("personal-library/" + user.id + "/")));
  const chosen = owners.length ? owners : users.length === 1 ? users : []; if (!chosen.length) throw new Error("Which account is yours is not clear.");
  console.error("        " + chosen.map(user => user.email).join(", ")); console.log(chosen.map(user => user.id).join(","));' --input-type=module)

echo "2 of 4  Signing in to Supabase"
supabase projects list >/dev/null 2>&1 || supabase login

echo "3 of 4  Storing the Backblaze values in your project."
SECRETS=$(mktemp); trap 'rm -f "$SECRETS"' EXIT
for name in B2_BUCKET B2_REGION B2_KEY_ID B2_APPLICATION_KEY; do
  value=$(setting $name); [ -n "$value" ] || { echo "$name is missing in .env."; exit 1; }
  echo "$name=$value" >> "$SECRETS"
done
echo "LIBRARY_USERS=$USERS" >> "$SECRETS"
# Running this script is the yes that the tool asks for before it changes an online project.
supabase secrets set --remote="$REF" --env-file "$SECRETS" --yes

echo "4 of 4  Switching it on"
# The function checks every sign-in with Supabase itself, so the older check in front of it is left off.
supabase functions deploy library --remote="$REF" --no-verify-jwt --use-api --yes
sleep 3
code=$(curl -s -o /dev/null -w '%{http_code}' "$URL/functions/v1/library/files")
[ "$code" = 401 ] && echo "Done. It is running, and refuses anyone who is not signed in." || { echo "It answered $code instead of 401. Something is not right yet."; exit 1; }
