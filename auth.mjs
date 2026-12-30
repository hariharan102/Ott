import { randomBytes } from 'node:crypto';

const cookieName = 'library_session';
const sessionTime = 7 * 24 * 60 * 60;
export const userIdPattern = /^[0-9a-f]{8}-(?:[0-9a-f]{4}-){3}[0-9a-f]{12}$/i;

export function createAuth({ SUPABASE_URL: url, SUPABASE_PUBLISHABLE_KEY: key }) {
  const origin = new URL(url ?? '');
  if (!/^https:\/\/[a-z0-9]+\.supabase\.co\/$/.test(origin.href) || !key?.startsWith('sb_publishable_')) {
    throw new Error('Set the Supabase project URL and publishable key in .env.');
  }

  const sessions = new Map();
  async function request(path, { bearer, body } = {}) {
    const headers = { apikey: key };
    if (bearer) headers.Authorization = 'Bearer ' + bearer;
    if (body) headers['Content-Type'] = 'application/json';
    return fetch(new URL('/auth/v1/' + path, origin), {
      method: 'POST', headers, body: body && JSON.stringify(body),
      redirect: 'error', signal: AbortSignal.timeout(12000),
    });
  }

  function sessionID(req) {
    return req.headers.cookie?.split(';').map(value => value.trim())
      .find(value => value.startsWith(cookieName + '='))?.slice(cookieName.length + 1);
  }

  function cookie(res, id, maxAge) {
    res.setHeader('Set-Cookie', `${cookieName}=${id}; Path=/; HttpOnly; SameSite=Strict; Max-Age=${maxAge}`);
  }

  function update(session, tokens) {
    if (!userIdPattern.test(tokens.user?.id ?? '') || !tokens.access_token || !tokens.refresh_token
        || !Number.isFinite(tokens.expires_in) || tokens.expires_in <= 0
        || (session.user && session.user.id !== tokens.user.id)) {
      throw new Error('Supabase returned an invalid session.');
    }
    session.user = { id: tokens.user.id, email: tokens.user.email ?? '' };
    session.access = tokens.access_token;
    session.refresh = tokens.refresh_token;
    session.expires = Date.now() + tokens.expires_in * 1000;
  }

  async function refresh(id, session) {
    const result = await request('token?grant_type=refresh_token', { body: { refresh_token: session.refresh } });
    if (result.status === 400 || result.status === 401 || result.status === 403) {
      sessions.delete(id);
      return false;
    }
    if (!result.ok) throw new Error('Could not refresh the sign-in session.');
    update(session, await result.json());
    return true;
  }

  return {
    async login(req, res, credentials) {
      const result = await request('token?grant_type=password', { body: credentials });
      if ([400, 401, 403, 422].includes(result.status)) return null;
      if (result.status === 429) throw Object.assign(new Error('Too many sign-in attempts. Try again shortly.'), { status: 429 });
      if (!result.ok) throw new Error('Supabase sign-in is unavailable.');
      const session = { until: Date.now() + sessionTime * 1000 };
      update(session, await result.json());
      for (const [id, entry] of sessions) if (entry.until <= Date.now()) sessions.delete(id);
      sessions.delete(sessionID(req));
      const id = randomBytes(32).toString('base64url');
      sessions.set(id, session);
      cookie(res, id, sessionTime);
      return session.user;
    },

    async user(req, res) {
      const id = sessionID(req);
      const session = sessions.get(id);
      if (!session) return null;
      if (session.until <= Date.now()) {
        sessions.delete(id);
        cookie(res, '', 0);
        return null;
      }
      if (session.expires <= Date.now() + 15000) {
        session.pending ??= refresh(id, session).finally(() => { session.pending = undefined; });
        if (!await session.pending) {
          cookie(res, '', 0);
          return null;
        }
      }
      return session.user;
    },

    async logout(req, res) {
      const id = sessionID(req);
      const session = sessions.get(id);
      sessions.delete(id);
      cookie(res, '', 0);
      if (session) {
        await request('logout?scope=local', { bearer: session.access }).catch(() => undefined);
      }
    },
  };
}
