#!/bin/bash
# Switches on the library's cloud part in the Supabase project from .env, or brings it up to date. Safe to run again.
# It adds the tables of who may do what and of the songs, gives the project the Backblaze and Cloudflare R2 values, and sends the function.
# No other key is sent. A role that was changed in Supabase stays as it is.
# Before each change Supabase's tool asks for a yes.
set -euo pipefail
cd "$(dirname "$0")/.."
setting() { sed -n "s/^$1=//p" .env | tail -1 | tr -d '"'"'"' \r'; }
URL=$(setting SUPABASE_URL); REF=$(sed -E 's#^https://([a-z0-9]+)\.supabase\.co/?$#\1#' <<<"$URL")
[[ $REF =~ ^[a-z0-9]+$ ]] || { echo "SUPABASE_URL in .env is not a Supabase project address."; exit 1; }
supabase() { npx --yes supabase@3 "$@"; }

echo "1 of 5  Finding the account whose films these are"
OWNER=$(node --env-file=.env -e '
  const answer = await fetch(process.env.SUPABASE_URL + "/auth/v1/admin/users?per_page=1000", { headers: { apikey: process.env.SUPABASE_SECRET_KEY } });
  const { users } = await answer.json(); if (!users?.length) throw new Error("No account was found.");
  const { connect } = await import("./backblaze.mjs"); const files = await (await connect()).list("personal-library/");
  const owners = users.filter(user => files.some(file => file.key.startsWith("personal-library/" + user.id + "/")));
  const chosen = owners.length ? owners : users; if (chosen.length !== 1) throw new Error("Which account owns the library is not clear.");
  console.error("        " + chosen[0].email); console.log(chosen[0].id);' --input-type=module)
[[ $OWNER =~ ^[0-9a-f-]{36}$ ]] || { echo "No owner was found."; exit 1; }

echo "2 of 5  Signing in to Supabase"
supabase projects list >/dev/null 2>&1 || supabase login

WORK=$(mktemp -d); trap 'rm -rf "$WORK"' EXIT
echo "3 of 5  Adding the tables. If there is no admin yet, the owner becomes one."
cat supabase/migrations/*.sql > "$WORK/members.sql"
echo "update public.library_members set role = 'admin' where user_id = '$OWNER' and not exists (select 1 from public.library_members where role = 'admin');" >> "$WORK/members.sql"
supabase db query --remote="$REF" --file "$WORK/members.sql"

echo "4 of 5  Storing the storage values in your project"
for name in B2_BUCKET B2_REGION B2_KEY_ID B2_APPLICATION_KEY; do
  value=$(setting $name); [ -n "$value" ] || { echo "$name is missing in .env."; exit 1; }
  echo "$name=$value" >> "$WORK/secrets"
done
# Music is optional: without these the film apps work as before.
for name in R2_BUCKET R2_ENDPOINT R2_KEY_ID R2_SECRET_KEY; do
  value=$(setting $name); [ -z "$value" ] || echo "$name=$value" >> "$WORK/secrets"
done
echo "LIBRARY_OWNER=$OWNER" >> "$WORK/secrets"
supabase secrets set --remote="$REF" --env-file "$WORK/secrets"

echo "5 of 5  Sending the function"
# The function checks every sign-in with Supabase itself, so the older check in front of it is left off.
supabase functions deploy library --remote="$REF" --no-verify-jwt --use-api
sleep 3
code=$(curl -s -o /dev/null -w '%{http_code}' "$URL/functions/v1/library/files")
[ "$code" = 401 ] && echo "Done. It is running, and refuses anyone who is not signed in." || { echo "It answered $code instead of 401. Something is not right yet."; exit 1; }
KEY=$(setting SUPABASE_PUBLISHABLE_KEY)
if curl -s -H "apikey: $KEY" "$URL/auth/v1/settings" | grep -q '"mailer_autoconfirm":false'; then
  echo "New accounts still have to confirm their email first, and Supabase's own mail only reaches your team."
  echo "To let people straight in: Supabase, Authentication, Sign In / Providers, Email, and switch off Confirm email."
fi
