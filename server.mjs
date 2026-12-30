import { createServer } from 'node:http';
import { createReadStream } from 'node:fs';
import { pipeline } from 'node:stream/promises';
import { randomUUID } from 'node:crypto';
import { createAuth, userIdPattern } from './auth.mjs';
import { connect } from './storage.mjs';
import { contentType } from './media.mjs';

const publicFiles = new Map([
  ['/', ['index.html', 'text/html']],
  ['/style.css', ['style.css', 'text/css']],
  ['/app.js', ['app.js', 'text/javascript']],
]);
const storage = await connect();
const auth = createAuth(process.env);
// Beside the original, so a file and its chosen picture share one ID.
const thumbnailPath = 'thumbnail/image.jpg';
const thumbnailLimit = 5 * 1024 * 1024;
const libraryPrefix = user => 'personal-library/' + user.id + '/';

function filename(value) {
  if (!value || value === '.' || value === '..' || /[\\/\x00-\x1f\x7f]/.test(value)
      || Buffer.byteLength(value) > 200) {
    throw Object.assign(new Error('Invalid filename.'), { status: 400 });
  }
  return value;
}

function json(response, value, status = 200) {
  response.writeHead(status, { 'Content-Type': 'application/json' });
  response.end(JSON.stringify(value));
}

async function requestJSON(request) {
  let input = '';
  for await (const chunk of request) {
    input += chunk;
    if (input.length > 8192) throw Object.assign(new Error('Request is too large.'), { status: 413 });
  }
  try { return JSON.parse(input); } catch {
    throw Object.assign(new Error('Invalid request data.'), { status: 400 });
  }
}

async function credentials(request) {
  const data = await requestJSON(request);
  if (typeof data?.email !== 'string' || typeof data?.password !== 'string'
      || !data.email.trim() || !data.password) {
    throw Object.assign(new Error('Enter your email and password.'), { status: 400 });
  }
  return { email: data.email.trim(), password: data.password };
}

async function listFiles(prefix) {
  const objects = await storage.list(prefix);
  const thumbnails = new Map(objects.filter(({ key }) => key.endsWith('/' + thumbnailPath))
    .map(({ key, modified }) => [key.slice(prefix.length).split('/')[0], modified]));
  return objects.flatMap(({ key, size, modified }) => {
    const [id, folder, name, extra] = key.slice(prefix.length).split('/');
    if (!userIdPattern.test(id) || !name || folder !== 'source' || extra !== undefined) return [];
    const type = contentType(name);
    return [{
      id, name, size, modified, type, thumbnail: thumbnails.get(id) ?? null,
    }];
  }).sort((a, b) => new Date(b.modified) - new Date(a.modified));
}

async function upload(prefix, name, request) {
  const id = randomUUID();
  // Without a declared size this is NaN, and the file goes to the main storage.
  const size = Number.parseInt(request.headers['content-length'], 10);
  await storage.save(prefix + id + '/source/' + name, request, contentType(name), size);
  return { id };
}

async function thumbnail(request, response, url, prefix) {
  const id = url.searchParams.get('id') ?? '';
  if (!userIdPattern.test(id)) return json(response, { error: 'Invalid file ID.' }, 400);
  const key = prefix + id + '/' + thumbnailPath;
  if (request.method === 'GET') {
    const file = await storage.read(key);
    response.writeHead(file.status, { ...file.headers, 'Content-Type': 'image/jpeg' });
    return pipeline(file.body, response);
  }
  if (request.method === 'DELETE') {
    await storage.remove(key);
    return json(response, { ok: true });
  }
  const parts = [];
  let size = 0;
  for await (const part of request) {
    size += part.length;
    if (size > thumbnailLimit) throw Object.assign(new Error('The thumbnail is too large.'), { status: 413 });
    parts.push(part);
  }
  const image = Buffer.concat(parts);
  if (image.length < 4 || image.readUIntBE(0, 3) !== 0xffd8ff) {
    return json(response, { error: 'The thumbnail must be a JPEG image.' }, 415);
  }
  if (!(await storage.list(prefix + id + '/source/')).length) return json(response, { error: 'File not found.' }, 404);
  await storage.save(key, image, 'image/jpeg');
  return json(response, { ok: true }, 201);
}

async function serveFile(request, response, url, prefix) {
  const id = url.searchParams.get('id') ?? '';
  if (!userIdPattern.test(id)) return json(response, { error: 'Invalid file ID.' }, 400);
  const name = filename(url.searchParams.get('name'));
  const download = url.searchParams.has('download');
  const type = contentType(name);
  const key = prefix + id + '/source/' + name;
  const file = await storage.read(key, request.headers.range);
  const headers = { ...file.headers, 'Accept-Ranges': 'bytes', 'Content-Type': type };
  if (download || type === 'application/octet-stream') {
    headers['Content-Disposition'] = "attachment; filename*=UTF-8''"
      + encodeURIComponent(name).replace(/['()*]/g, character => '%' + character.charCodeAt(0).toString(16));
  }
  response.writeHead(file.status, headers);
  if (file.body) await pipeline(file.body, response);
  else response.end();
}

const server = createServer({ requestTimeout: 0 }, async (request, response) => {
  response.setHeader('X-Content-Type-Options', 'nosniff');
  response.setHeader('Cache-Control', 'private, no-store');
  response.setHeader('Content-Security-Policy', "default-src 'self'; base-uri 'none'; frame-ancestors 'none'; form-action 'self'");
  try {
    const host = request.headers.host ?? '';
    if (!/^(127\.0\.0\.1|localhost)(:\d+)?$/.test(host)) {
      return json(response, { error: 'Local requests only.' }, 403);
    }
    const url = new URL(request.url, 'http://' + host);
    const method = request.method;
    if (['PUT', 'POST', 'DELETE'].includes(method)
        && request.headers.origin !== url.origin) {
      return json(response, { error: 'Unexpected request origin.' }, 403);
    }
    const asset = publicFiles.get(url.pathname);
    if (asset && method === 'GET') {
      const [path, type] = asset;
      response.writeHead(200, { 'Content-Type': type });
      return await pipeline(createReadStream(new URL('./public/' + path, import.meta.url)), response);
    }
    if (url.pathname === '/api/login' && method === 'POST') {
      const user = await auth.login(request, response, await credentials(request));
      return user ? json(response, { user }) : json(response, { error: 'Email or password is incorrect, or your email has not been confirmed.' }, 401);
    }
    if (url.pathname === '/api/logout' && method === 'POST') {
      await auth.logout(request, response);
      return json(response, { ok: true });
    }

    const user = await auth.user(request, response);
    if (!user) return json(response, { error: 'Sign in to open your library.' }, 401);
    const prefix = libraryPrefix(user);
    if (url.pathname === '/api/session' && method === 'GET') return json(response, { user });
    if (url.pathname === '/api/files' && method === 'GET') {
      return json(response, { files: await listFiles(prefix) });
    }
    if (url.pathname === '/api/file' && method === 'PUT') {
      return json(response, await upload(prefix, filename(url.searchParams.get('name')), request), 201);
    }
    if (url.pathname === '/api/file' && method === 'GET') return await serveFile(request, response, url, prefix);
    if (url.pathname === '/api/file' && method === 'DELETE') {
      const id = url.searchParams.get('id') ?? '';
      if (!userIdPattern.test(id)) return json(response, { error: 'Invalid file ID.' }, 400);
      await storage.remove(prefix + id + '/');
      return json(response, { ok: true });
    }
    if (url.pathname === '/api/thumbnail' && ['GET', 'PUT', 'DELETE'].includes(method)) {
      return await thumbnail(request, response, url, prefix);
    }
    return json(response, { error: 'Not found.' }, 404);
  } catch (error) {
    if (response.headersSent || response.destroyed) return response.destroy();
    const status = error.status ?? (error.code === 'ENOENT' ? 404 : 500);
    if (status === 500) console.error(error.name, error.code ?? 'Request failed');
    json(response, { error: status === 500 ? 'Request failed. Please try again.' : error.message }, status);
  }
});

server.listen(Number(process.env.PORT ?? 8787), '127.0.0.1', () => {
  console.log(`Personal Library at http://127.0.0.1:${server.address().port}`);
});
