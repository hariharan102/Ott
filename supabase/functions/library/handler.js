// Checks who is asking and what they may do, and answers with short-lived private links to the library's files in Backblaze B2.
// There is one library. Admins look after it. Viewers see its films, and nothing else in it.
// Films never pass through here: the app streams and uploads them directly. Web standards only, so Node can test it.

const uuid = /^[0-9a-f]{8}-(?:[0-9a-f]{4}-){3}[0-9a-f]{12}$/i;
const linkTime = 12 * 60 * 60;
const partSize = 50_000_000;
const largest = 100_000_000_000;
const thumbnailLimit = 5 * 1024 * 1024;
const types = {
  mp4: 'video/mp4', m4v: 'video/mp4', mov: 'video/quicktime', mkv: 'video/x-matroska', webm: 'video/webm', avi: 'video/x-msvideo',
  mpeg: 'video/mpeg', mpg: 'video/mpeg', ts: 'video/mp2t', m2ts: 'video/mp2t', '3gp': 'video/3gpp', flv: 'video/x-flv', wmv: 'video/x-ms-wmv', ogv: 'video/ogg',
  jpg: 'image/jpeg', jpeg: 'image/jpeg', png: 'image/png', webp: 'image/webp', gif: 'image/gif', avif: 'image/avif', heic: 'image/heic', heif: 'image/heif',
  mp3: 'audio/mpeg', m4a: 'audio/mp4', wav: 'audio/wav', ogg: 'audio/ogg', flac: 'audio/flac', aac: 'audio/aac', opus: 'audio/ogg',
};
const typeOf = name => types[name.split('.').pop().toLowerCase()] ?? 'application/octet-stream';

const isFilm = name => typeOf(name).startsWith('video/');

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

export function bucket({ B2_BUCKET: name, B2_REGION: region, B2_KEY_ID: keyID, B2_APPLICATION_KEY: secret }, send = fetch) {
  if (!name || !/^[a-z0-9-]+$/.test(region ?? '') || !keyID || !secret) throw new Error('Set all B2 values.');
  const host = `s3.${region}.backblazeb2.com`;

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
    /** A plain delete only hides a file in B2, which goes on billing for it, so every version goes by its ID. */
    async remove(prefix) {
      for (let page = {}; ;) {
        const xml = await ask('GET', '', { versions: '', prefix, ...page });
        for (const item of [...blocks(xml, 'Version'), ...blocks(xml, 'DeleteMarker')]) await ask('DELETE', read(item, 'Key'), { versionId: read(item, 'VersionId') });
        if (read(xml, 'IsTruncated') !== 'true') return;
        page = { 'key-marker': read(xml, 'NextKeyMarker') ?? '', 'version-id-marker': read(xml, 'NextVersionIdMarker') ?? '' };
      }
    },
  };
}

// MARK: Requests

export function createHandler(environment, send = fetch) {
  const store = bucket(environment, send);
  const supabase = new URL(environment.SUPABASE_URL).origin;
  // The account whose folder in B2 is the library.
  if (!uuid.test(environment.LIBRARY_OWNER ?? '')) throw new Error('Set LIBRARY_OWNER.');
  const prefix = `personal-library/${environment.LIBRARY_OWNER.toLowerCase()}/`;

  /** The person's role: 'admin' or 'viewer'. Anyone else stops here. */
  async function role(request) {
    const token = /^Bearer (\S+)$/.exec(request.headers.get('authorization') ?? '')?.[1], apikey = request.headers.get('apikey');
    if (!token || !apikey) throw problem(401, 'Sign in to open your library.');
    const headers = { apikey, Authorization: 'Bearer ' + token };
    const response = await send(supabase + '/auth/v1/user', { headers, redirect: 'error' });
    if (response.status >= 500) throw problem(503, 'Sign-in is unavailable. Please try again.');
    const user = response.ok ? await response.json() : null;
    if (!uuid.test(user?.id ?? '')) throw problem(401, 'Sign in to open your library.');
    // Asked every time and as the person themselves, who can read this one row and change nothing.
    const found = await send(`${supabase}/rest/v1/library_members?select=role&user_id=eq.${user.id}`, { headers, redirect: 'error' });
    if (!found.ok) throw problem(503, 'Your access could not be checked. Please try again.');
    const [member] = await found.json();
    if (member?.role !== 'admin' && member?.role !== 'viewer') throw problem(403, 'This account has no access yet. Ask the owner of the library to let you in.');
    return member.role;
  }

  const body = async request => { try { return await request.json() ?? {}; } catch { throw problem(400, 'Invalid request data.'); } };

  const routes = {
    async 'GET /files'(_, __, admin) {
      const objects = await store.list(prefix), pictures = new Map();
      for (const { key, modified } of objects) if (key.endsWith('/thumbnail/image.jpg')) pictures.set(key.slice(prefix.length).split('/')[0], modified);
      const files = objects.flatMap(({ key, size, modified }) => {
        const [id, folder, name, more] = key.slice(prefix.length).split('/');
        return uuid.test(id) && folder === 'source' && name && more === undefined ? [{ id, name, size, modified, type: typeOf(name), thumbnail: pictures.get(id) ?? null }] : [];
      });
      return { admin, files: files.filter(file => admin || isFilm(file.name)).sort((a, b) => new Date(b.modified) - new Date(a.modified)) };
    },
    async 'GET /link'(_, query, admin) {
      const name = filename(query.get('name'));
      if (!admin && !isFilm(name)) throw problem(403, 'Only an admin can open this.');
      return { url: await store.link('GET', `${prefix}${identifier(query.get('id'))}/source/${name}`, { 'response-content-type': typeOf(name) }) };
    },
    async 'GET /thumbnail'(_, query) {
      return { url: await store.link('GET', `${prefix}${identifier(query.get('id'))}/thumbnail/image.jpg`) };
    },
    async 'PUT /thumbnail'(request, query) {
      const id = identifier(query.get('id'));
      if (Number(request.headers.get('content-length')) > thumbnailLimit) throw problem(413, 'The thumbnail is too large.');
      const image = new Uint8Array(await request.arrayBuffer());
      if (image.length > thumbnailLimit) throw problem(413, 'The thumbnail is too large.');
      if (image[0] !== 0xff || image[1] !== 0xd8 || image[2] !== 0xff) throw problem(415, 'The thumbnail must be a JPEG image.');
      if (!(await store.list(`${prefix}${id}/source/`)).length) throw problem(404, 'File not found.');
      await store.ask('PUT', `${prefix}${id}/thumbnail/image.jpg`, {}, image);
      return { ok: true };
    },
    async 'DELETE /thumbnail'(_, query) {
      await store.remove(`${prefix}${identifier(query.get('id'))}/thumbnail/image.jpg`);
      return { ok: true };
    },
    async 'DELETE /file'(_, query) {
      await store.remove(`${prefix}${identifier(query.get('id'))}/`);
      return { ok: true };
    },
    /** Links to send a new file to: one, or one for each part of a large film. */
    async 'POST /upload'(request) {
      const { name, size } = await body(request);
      if (!Number.isSafeInteger(size) || size < 0 || size > largest) throw problem(400, 'Invalid file size.');
      const id = crypto.randomUUID(), key = `${prefix}${id}/source/${filename(name)}`;
      if (size <= partSize) return { id, partSize, urls: [await store.link('PUT', key)] };
      const uploadId = store.read(await store.ask('POST', key, { uploads: '' }), 'UploadId');
      const count = Math.ceil(size / partSize);
      return { id, partSize, uploadId, urls: await Promise.all(Array.from({ length: count }, (_, at) => store.link('PUT', key, { partNumber: String(at + 1), uploadId }, 48 * 60 * 60))) };
    },
    async 'POST /upload/finish'(request) {
      const { id, name, uploadId, tags } = await body(request);
      if (typeof uploadId !== 'string' || !Array.isArray(tags) || !tags.length || tags.length > 10_000 || !tags.every(tag => /^"?[0-9a-f-]{1,80}"?$/i.test(tag))) throw problem(400, 'Invalid upload.');
      const parts = tags.map((tag, at) => `<Part><PartNumber>${at + 1}</PartNumber><ETag>"${tag.replaceAll('"', '')}"</ETag></Part>`).join('');
      await store.ask('POST', `${prefix}${identifier(id)}/source/${filename(name)}`, { uploadId }, `<CompleteMultipartUpload>${parts}</CompleteMultipartUpload>`);
      return { ok: true };
    },
    /** Parts of a stopped upload would be billed for ever. */
    async 'POST /upload/stop'(request) {
      const { id, name, uploadId } = await body(request);
      if (typeof uploadId !== 'string') throw problem(400, 'Invalid upload.');
      await store.ask('DELETE', `${prefix}${identifier(id)}/source/${filename(name)}`, { uploadId });
      return { ok: true };
    },
  };

  return async request => {
    try {
      const url = new URL(request.url), route = routes[`${request.method} ${url.pathname.replace(/^(\/functions\/v1)?\/library(?=\/)/, '')}`];
      if (!route) return json({ error: 'Not found.' }, 404);
      const admin = await role(request) === 'admin';
      // Everything that is not reading changes the library.
      if (request.method !== 'GET' && !admin) throw problem(403, 'Only an admin can change the library.');
      return json(await route(request, url.searchParams, admin));
    } catch (error) {
      if (!error.status) console.error(error.name, error.message);
      return json({ error: error.status ? error.message : 'Request failed. Please try again.' }, error.status ?? 500);
    }
  };
}
