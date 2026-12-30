// Checks who is asking and what they may do, and answers with short-lived private links to the library's files.
// There is one library with two shelves: films in Backblaze B2, and music in Cloudflare R2 under /library/music.
// Admins look after it. Viewers watch and listen, and see nothing else in it.
// Files never pass through here: the apps stream and upload them directly. Web standards only, so Node can test it.

const uuid = /^[0-9a-f]{8}-(?:[0-9a-f]{4}-){3}[0-9a-f]{12}$/i;
const linkTime = 12 * 60 * 60;
const partSize = 50_000_000;
const largest = 100_000_000_000;
// R2 is free up to 10 GB for the whole Cloudflare account. The gap is for the account's other buckets.
const musicLimit = 9_000_000_000;
const thumbnailLimit = 5 * 1024 * 1024;
const types = {
  mp4: 'video/mp4', m4v: 'video/mp4', mov: 'video/quicktime', mkv: 'video/x-matroska', webm: 'video/webm', avi: 'video/x-msvideo',
  mpeg: 'video/mpeg', mpg: 'video/mpeg', ts: 'video/mp2t', m2ts: 'video/mp2t', '3gp': 'video/3gpp', flv: 'video/x-flv', wmv: 'video/x-ms-wmv', ogv: 'video/ogg',
  jpg: 'image/jpeg', jpeg: 'image/jpeg', png: 'image/png', webp: 'image/webp', gif: 'image/gif', avif: 'image/avif', heic: 'image/heic', heif: 'image/heif',
  mp3: 'audio/mpeg', m4a: 'audio/mp4', wav: 'audio/wav', ogg: 'audio/ogg', flac: 'audio/flac', aac: 'audio/aac', opus: 'audio/ogg', aif: 'audio/aiff', aiff: 'audio/aiff',
};
const typeOf = name => types[name.split('.').pop().toLowerCase()] ?? 'application/octet-stream';

const isFilm = name => typeOf(name).startsWith('video/');
const isSong = name => typeOf(name).startsWith('audio/');

const problem = (status, message) => Object.assign(new Error(message), { status });
const json = (value, status = 200) => new Response(JSON.stringify(value), { status, headers: { 'Content-Type': 'application/json', 'Cache-Control': 'no-store' } });

function filename(value) {
  if (typeof value !== 'string' || !value || value === '.' || value === '..' || /[\\/\x00-\x1f\x7f]/.test(value) || new TextEncoder().encode(value).length > 200) {
    throw problem(400, 'Invalid filename.');
  }
  return value;
}
function identifier(value) {
  if (!uuid.test(value ?? '')) throw problem(400, 'Invalid file ID.');
  return value.toLowerCase();
}

// MARK: Backblaze, signed the way every S3 service expects

const text = new TextEncoder();
const hex = bytes => [...new Uint8Array(bytes)].map(byte => byte.toString(16).padStart(2, '0')).join('');
const encode = value => encodeURIComponent(value).replace(/[!'()*]/g, letter => '%' + letter.charCodeAt(0).toString(16).toUpperCase());
const sha256 = async value => hex(await crypto.subtle.digest('SHA-256', text.encode(value)));
async function hmac(key, value) {
  const imported = await crypto.subtle.importKey('raw', typeof key === 'string' ? text.encode(key) : key, { name: 'HMAC', hash: 'SHA-256' }, false, ['sign']);
  return crypto.subtle.sign('HMAC', imported, text.encode(value));
}

/** One private bucket. Set `versioned` when a plain delete only hides a file. */
export function bucket({ name, host, region, keyID, secret, versioned }, send = fetch) {

  async function link(method, key, query = {}, seconds = linkTime) {
    const time = new Date().toISOString().replace(/[-:]|\.\d{3}/g, ''), day = time.slice(0, 8), scope = `${day}/${region}/s3/aws4_request`;
    const path = `/${name}` + (key ? '/' + key.split('/').map(encode).join('/') : '');
    const values = {
      ...query, 'X-Amz-Algorithm': 'AWS4-HMAC-SHA256', 'X-Amz-Credential': `${keyID}/${scope}`, 'X-Amz-Date': time,
      'X-Amz-Expires': String(seconds), 'X-Amz-SignedHeaders': 'host',
    };
    const search = Object.entries(values).map(([a, b]) => [encode(a), encode(b)]).sort(([a], [b]) => (a < b ? -1 : 1)).map(pair => pair.join('=')).join('&');
    const request = `${method}\n${path}\n${search}\nhost:${host}\n\nhost\nUNSIGNED-PAYLOAD`;
    let signing = await hmac('AWS4' + secret, day);
    for (const step of [region, 's3', 'aws4_request']) signing = await hmac(signing, step);
    const signature = hex(await hmac(signing, `AWS4-HMAC-SHA256\n${time}\n${scope}\n${await sha256(request)}`));
    return `https://${host}${path}?${search}&X-Amz-Signature=${signature}`;
  }

  async function ask(method, key, query, body) {
    const response = await send(await link(method, key, query, 300), { method, body, redirect: 'error' });
    const answer = await response.text();
    // Completing an upload can answer 200 and still carry an error.
    if (!response.ok || /<Error>/.test(answer)) {
      console.error('Storage', method, response.status, /<Code>([^<]*)/.exec(answer)?.[1] ?? '');
      throw problem(502, 'The storage did not answer. Please try again.');
    }
    return answer;
  }

  const plain = value => value.replace(/&(lt|gt|quot|apos|amp|#(\d+)|#x([0-9a-f]+));/gi, (_, word, ten, sixteen) =>
    ten ? String.fromCodePoint(ten) : sixteen ? String.fromCodePoint(parseInt(sixteen, 16)) : { lt: '<', gt: '>', quot: '"', apos: "'", amp: '&' }[word.toLowerCase()]);
  const read = (xml, tag) => { const found = new RegExp(`<${tag}>([^<]*)</${tag}>`).exec(xml); return found ? plain(found[1]) : undefined; };
  const blocks = (xml, tag) => [...xml.matchAll(new RegExp(`<${tag}>(.*?)</${tag}>`, 'gs'))].map(found => found[1]);

  return {
    link, ask, read,
    async list(prefix) {
      const files = [];
      for (let next; ;) {
        const xml = await ask('GET', '', { 'list-type': '2', prefix, ...(next && { 'continuation-token': next }) });
        for (const item of blocks(xml, 'Contents')) files.push({ key: read(item, 'Key'), size: Number(read(item, 'Size')), modified: read(item, 'LastModified') });
        next = read(xml, 'NextContinuationToken');
        if (!next) return files;
      }
    },
    async remove(prefix) {
      if (!versioned) {
        for (const { key } of await this.list(prefix)) await ask('DELETE', key);
        return;
      }
      for (let page = {}; ;) {
        const xml = await ask('GET', '', { versions: '', prefix, ...page });
        for (const item of [...blocks(xml, 'Version'), ...blocks(xml, 'DeleteMarker')]) await ask('DELETE', read(item, 'Key'), { versionId: read(item, 'VersionId') });
        if (read(xml, 'IsTruncated') !== 'true') return;
        page = { 'key-marker': read(xml, 'NextKeyMarker') ?? '', 'version-id-marker': read(xml, 'NextVersionIdMarker') ?? '' };
      }
    },
  };
}

function films({ B2_BUCKET: name, B2_REGION: region, B2_KEY_ID: keyID, B2_APPLICATION_KEY: secret }, send) {
  if (!name || !/^[a-z0-9-]+$/.test(region ?? '') || !keyID || !secret) throw new Error('Set all B2 values.');
  // A plain delete only hides a file in B2, which goes on billing for it, so every version goes by its ID.
  return bucket({ name, host: `s3.${region}.backblazeb2.com`, region, keyID, secret, versioned: true }, send);
}

/** Nothing when the music bucket has not been set up. The films do not depend on it. */
function music({ R2_BUCKET: name, R2_ENDPOINT: endpoint, R2_KEY_ID: keyID, R2_SECRET_KEY: secret }, send) {
  if (!name || !keyID || !secret || !/^https:\/\/[0-9a-f]{32}(\.eu)?\.r2\.cloudflarestorage\.com\/?$/.test(endpoint ?? '')) return null;
  return bucket({ name, host: new URL(endpoint).host, region: 'auto', keyID, secret, versioned: false }, send);
}

// MARK: Requests

export function createHandler(environment, send = fetch) {
  const shelves = { films: films(environment, send), music: music(environment, send) };
  const supabase = new URL(environment.SUPABASE_URL).origin;
  // The account whose folder in each bucket is the library.
  if (!uuid.test(environment.LIBRARY_OWNER ?? '')) throw new Error('Set LIBRARY_OWNER.');
  const prefix = `personal-library/${environment.LIBRARY_OWNER.toLowerCase()}/`;

  /** Who is asking: whether they are an admin, and `table` to ask the database as them. Anyone without a role stops here. */
  async function person(request) {
    const token = /^Bearer (\S+)$/.exec(request.headers.get('authorization') ?? '')?.[1], apikey = request.headers.get('apikey');
    if (!token || !apikey) throw problem(401, 'Sign in to open your library.');
    const headers = { apikey, Authorization: 'Bearer ' + token };
    const response = await send(supabase + '/auth/v1/user', { headers, redirect: 'error' });
    // Only a real refusal may sign someone out. Being busy is not one.
    if (!response.ok && ![401, 403].includes(response.status)) throw problem(503, 'Sign-in is unavailable. Please try again.');
    const user = response.ok ? await response.json() : null;
    if (!uuid.test(user?.id ?? '')) throw problem(401, 'Sign in to open your library.');
    // Asked every time and as the person themselves, who can read this one row and change nothing.
    const found = await send(`${supabase}/rest/v1/library_members?select=role&user_id=eq.${user.id}`, { headers, redirect: 'error' });
    if (!found.ok) throw problem(503, 'Your access could not be checked. Please try again.');
    const [member] = await found.json();
    if (member?.role !== 'admin' && member?.role !== 'viewer') throw problem(403, 'This account has no access yet. Ask the owner of the library to let you in.');

    /** The table of songs. Its own rules decide again who may read and write. */
    async function table(method, query, row) {
      const answer = await send(`${supabase}/rest/v1/songs?${query}`, {
        method, redirect: 'error', body: row && JSON.stringify(row),
        headers: { ...headers, ...(row && { 'Content-Type': 'application/json', Prefer: 'resolution=merge-duplicates,return=minimal' }) },
      });
      if (!answer.ok) { console.error('Songs', method, answer.status); throw problem(502, 'The list of songs did not answer. Please try again.'); }
      return method === 'GET' ? answer.json() : undefined;
    }
    return { admin: member.role === 'admin', table };
  }

  const body = async request => { try { return await request.json() ?? {}; } catch { throw problem(400, 'Invalid request data.'); } };

  async function list(store) {
    const objects = await store.list(prefix), pictures = new Map();
    for (const { key, modified } of objects) if (key.endsWith('/thumbnail/image.jpg')) pictures.set(key.slice(prefix.length).split('/')[0], modified);
    return objects.flatMap(({ key, size, modified }) => {
      const [id, folder, name, more] = key.slice(prefix.length).split('/');
      return uuid.test(id) && folder === 'source' && name && more === undefined ? [{ id, name, size, modified, type: typeOf(name), thumbnail: pictures.get(id) ?? null }] : [];
    }).sort((a, b) => new Date(b.modified) - new Date(a.modified));
  }

  // The same for both shelves.
  const shared = {
    async 'GET /thumbnail'({ store, query }) {
      return { url: await store.link('GET', `${prefix}${identifier(query.get('id'))}/thumbnail/image.jpg`) };
    },
    async 'PUT /thumbnail'({ store, request, query }) {
      const id = identifier(query.get('id'));
      if (Number(request.headers.get('content-length')) > thumbnailLimit) throw problem(413, 'The thumbnail is too large.');
      const image = new Uint8Array(await request.arrayBuffer());
      if (image.length > thumbnailLimit) throw problem(413, 'The thumbnail is too large.');
      if (image[0] !== 0xff || image[1] !== 0xd8 || image[2] !== 0xff) throw problem(415, 'The thumbnail must be a JPEG image.');
      if (!(await store.list(`${prefix}${id}/source/`)).length) throw problem(404, 'File not found.');
      await store.ask('PUT', `${prefix}${id}/thumbnail/image.jpg`, {}, image);
      return { ok: true };
    },
    async 'DELETE /thumbnail'({ store, query }) {
      await store.remove(`${prefix}${identifier(query.get('id'))}/thumbnail/image.jpg`);
      return { ok: true };
    },
    async 'DELETE /file'({ store, query }) {
      await store.remove(`${prefix}${identifier(query.get('id'))}/`);
      return { ok: true };
    },
    /** Links to send a new file to: one, or one for each part of a large file. */
    async 'POST /upload'({ store, request, accepts }) {
      const { name, size } = await body(request);
      if (!Number.isSafeInteger(size) || size < 0 || size > largest) throw problem(400, 'Invalid file size.');
      const id = crypto.randomUUID(), key = `${prefix}${id}/source/${filename(name)}`;
      await accepts?.(name, size);
      if (size <= partSize) return { id, partSize, urls: [await store.link('PUT', key)] };
      const uploadId = store.read(await store.ask('POST', key, { uploads: '' }), 'UploadId');
      const count = Math.ceil(size / partSize);
      return { id, partSize, uploadId, urls: await Promise.all(Array.from({ length: count }, (_, at) => store.link('PUT', key, { partNumber: String(at + 1), uploadId }, 48 * 60 * 60))) };
    },
    async 'POST /upload/finish'({ store, request }) {
      const { id, name, uploadId, tags } = await body(request);
      if (typeof uploadId !== 'string' || !Array.isArray(tags) || !tags.length || tags.length > 10_000 || !tags.every(tag => /^"?[0-9a-f-]{1,80}"?$/i.test(tag))) throw problem(400, 'Invalid upload.');
      const parts = tags.map((tag, at) => `<Part><PartNumber>${at + 1}</PartNumber><ETag>"${tag.replaceAll('"', '')}"</ETag></Part>`).join('');
      await store.ask('POST', `${prefix}${identifier(id)}/source/${filename(name)}`, { uploadId }, `<CompleteMultipartUpload>${parts}</CompleteMultipartUpload>`);
      return { ok: true };
    },
    /** Parts of a stopped upload would be billed for ever. */
    async 'POST /upload/stop'({ store, request }) {
      const { id, name, uploadId } = await body(request);
      if (typeof uploadId !== 'string') throw problem(400, 'Invalid upload.');
      await store.ask('DELETE', `${prefix}${identifier(id)}/source/${filename(name)}`, { uploadId });
      return { ok: true };
    },
  };

  const link = async (store, query) => {
    const name = filename(query.get('name'));
    return { url: await store.link('GET', `${prefix}${identifier(query.get('id'))}/source/${name}`, { 'response-content-type': typeOf(name) }) };
  };

  const routes = {
    films: {
      ...shared,
      async 'GET /files'({ store, admin }) {
        return { admin, files: (await list(store)).filter(file => admin || isFilm(file.name)) };
      },
      async 'GET /link'({ store, query, admin }) {
        if (!admin && !isFilm(filename(query.get('name')))) throw problem(403, 'Only an admin can open this.');
        return link(store, query);
      },
    },
    music: {
      ...shared,
      /** Every song with what is known about it and a link to its cover, so the app has the whole list in one answer. */
      async 'GET /files'({ store, admin, table }) {
        const known = new Map(), page = 1000;
        const files = (await list(store)).filter(file => isSong(file.name));
        for (let from = 0; files.length; from += page) {
          const rows = await table('GET', `select=id,title,artist,album,track,year,seconds&order=id&limit=${page}&offset=${from}`);
          for (const { id, ...song } of rows) known.set(id, song);
          if (rows.length < page) break;
        }
        return { admin, files: await Promise.all(files.map(async file => ({
          ...file, song: known.get(file.id) ?? null,
          cover: file.thumbnail ? await store.link('GET', `${prefix}${file.id}/thumbnail/image.jpg`) : null,
        }))) };
      },
      async 'GET /link'({ store, query }) {
        if (!isSong(filename(query.get('name')))) throw problem(400, 'This is not a song.');
        return link(store, query);
      },
      async 'POST /upload'(call) {
        return shared['POST /upload']({ ...call, async accepts(name, size) {
          if (!isSong(name)) throw problem(415, 'Only music can be added here.');
          const used = (await call.store.list('')).reduce((sum, file) => sum + file.size, 0);
          if (used + size > musicLimit) throw problem(413, 'The free 9 GB for music are used up. Delete some songs first.');
        } });
      },
      /** What a song is called, who made it, and where it belongs. */
      async 'PUT /about'({ request, table, query }) {
        const given = await body(request), words = value => typeof value === 'string' && value.trim() ? value.trim().slice(0, 300) : null;
        const number = (value, top) => Number.isFinite(value) && value > 0 && value <= top ? value : null;
        const whole = (value, top) => Number.isInteger(value) ? number(value, top) : null;
        await table('POST', 'on_conflict=id', {
          id: identifier(query.get('id')), title: words(given.title), artist: words(given.artist), album: words(given.album),
          track: whole(given.track, 9999), year: whole(given.year, 9999), seconds: number(given.seconds, 1e6),
        });
        return { ok: true };
      },
      async 'DELETE /file'(call) {
        const done = await shared['DELETE /file'](call);
        await call.table('DELETE', `id=eq.${identifier(call.query.get('id'))}`);
        return done;
      },
    },
  };

  return async request => {
    try {
      const url = new URL(request.url), path = url.pathname.replace(/^(\/functions\/v1)?\/library(?=\/)/, '');
      const shelf = path.startsWith('/music/') ? 'music' : 'films', route = routes[shelf][`${request.method} ${shelf === 'music' ? path.slice(6) : path}`];
      if (!route) return json({ error: 'Not found.' }, 404);
      const { admin, table } = await person(request);
      // Everything that is not reading changes the library.
      if (request.method !== 'GET' && !admin) throw problem(403, 'Only an admin can change the library.');
      const store = shelves[shelf];
      if (!store) throw problem(503, 'The music storage has not been set up yet.');
      return json(await route({ request, query: url.searchParams, admin, table, store }));
    } catch (error) {
      if (!error.status) console.error(error.name, error.message);
      return json({ error: error.status ? error.message : 'Request failed. Please try again.' }, error.status ?? 500);
    }
  };
}
