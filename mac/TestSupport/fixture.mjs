// Runs the real server.mjs with a stand-in for Supabase and an in-memory stand-in for B2.
// Nothing here reads .env, reaches the network or touches the real bucket.
//   FIXTURE_MEDIA=<folder> PORT=8791 node --import ./mac/TestSupport/fixture.mjs server.mjs
import { registerHooks } from 'node:module';

process.env.SUPABASE_URL = 'https://fixture.supabase.co';
process.env.SUPABASE_PUBLISHABLE_KEY = 'sb_publishable_fixture';
const id = '00000000-0000-4000-8000-000000000001';

globalThis.fetch = async (target, options) => {
  const url = new URL(target);
  if (url.hostname !== 'fixture.supabase.co') throw new Error('The fixture has no network.');
  if (url.pathname === '/auth/v1/logout') return new Response(null, { status: 204 });
  const { email, password } = JSON.parse(options.body);
  if (email !== 'one@example.test' || password !== 'local-fixture-password') return Response.json({}, { status: 400 });
  return Response.json({ user: { id, email }, access_token: 'fixture', refresh_token: 'fixture', expires_in: 3600 });
};

registerHooks({
  resolve: (specifier, context, next) => specifier === './backblaze.mjs'
    ? { url: new URL('./memory-storage.mjs', import.meta.url).href, shortCircuit: true }
    : next(specifier, context),
});
