// Runs the real cloud function (supabase/functions/library) with a stand-in for Supabase's sign-in and an
// in-memory stand-in for Backblaze. Nothing here reads .env, reaches the network or touches the real bucket.
//   FIXTURE_MEDIA=<folder> node android/TestSupport/cloud.mjs
// Then: adb reverse tcp:8792 tcp:8792, and build the app with
//   ./gradlew installDebug -PlibraryUrl=http://127.0.0.1:8792 -PlibraryKey=sb_publishable_fixture
import { createHash, randomUUID } from 'node:crypto';
import { createReadStream, readdirSync, statSync } from 'node:fs';
import { createServer } from 'node:http';
import { join } from 'node:path';
import { Readable } from 'node:stream';
import { createHandler } from '../../supabase/functions/library/handler.js';

const port = Number(process.env.PORT ?? 8792), here = `http://127.0.0.1:${port}`;
const user = { id: '00000000-0000-4000-8000-000000000001', email: 'one@example.test' };
// The owner, a friend who only watches, and someone nobody has let in yet.
const people = [
  { ...user, role: 'admin' },
  { id: '00000000-0000-4000-8000-000000000002', email: 'friend@example.test', role: 'viewer' },
  { id: '00000000-0000-4000-8000-000000000003', email: 'stranger@example.test', role: 'none' },
];
const publicly = ({ id, email }) => ({ id, email });
const password = 'local-fixture-password', cloud = 'https://s3.fixture.backblazeb2.com', bucket = '/films/';

// MARK: Storage

const files = new Map(), uploads = new Map();
const idFor = name => createHash('md5').update(name).digest('hex').replace(/^(.{8})(.{4})(.{4})(.{4})(.{12})$/, '$1-$2-$3-$4-$5');
const folder = process.env.FIXTURE_MEDIA;
for (const name of folder ? readdirSync(folder) : []) {
  const path = join(folder, name), { size, mtime } = statSync(path);
  files.set(`personal-library/${user.id}/${idFor(name)}/source/${name}`, { path, size, modified: mtime });
}
const put = (key, data) => files.set(key, { data, size: data.length, modified: new Date() });
const escape = text => text.replace(/[&<>]/g, letter => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;' })[letter]);

async function storage(method, url, body) {
  const key = decodeURIComponent(url.pathname).slice(bucket.length), query = url.searchParams, prefix = query.get('prefix') ?? '';
  const found = () => [...files].filter(([name]) => name.startsWith(prefix));
  if (query.has('list-type')) return new Response(found().map(([name, file]) => `<Contents><Key>${escape(name)}</Key><LastModified>${file.modified.toISOString()}</LastModified><Size>${file.size}</Size></Contents>`).join(''));
  if (query.has('versions')) return new Response(found().map(([name]) => `<Version><Key>${escape(name)}</Key><VersionId>1</VersionId></Version>`).join(''));
  if (query.has('uploads')) { const id = randomUUID(); uploads.set(id, []); return new Response(`<UploadId>${id}</UploadId>`); }
  const upload = uploads.get(query.get('uploadId'));
  if (query.has('uploadId') && !upload) return new Response('<Error><Code>NoSuchUpload</Code></Error>', { status: 404 });
  if (method === 'PUT') {
    const data = Buffer.from(body);
    if (upload) upload[Number(query.get('partNumber')) - 1] = data; else put(key, data);
    return new Response('', { headers: { ETag: `"${createHash('md5').update(data).digest('hex')}"` } });
  }
  if (method === 'POST') { put(key, Buffer.concat(upload)); uploads.delete(query.get('uploadId')); return new Response('<Done/>'); }
  if (method === 'DELETE') { if (upload) uploads.delete(query.get('uploadId')); else files.delete(key); return new Response(''); }
  throw new Error('Unexpected storage request.');
}

function send(response, url, range) {
  const file = files.get(decodeURIComponent(url.pathname).slice(bucket.length));
  if (!file) return response.writeHead(404).end();
  const match = /^bytes=(\d+)-(\d*)$/.exec(range ?? ''), start = match ? Number(match[1]) : 0;
  const end = match?.[2] ? Math.min(Number(match[2]), file.size - 1) : file.size - 1;
  if (match && start >= file.size) return response.writeHead(416, { 'Content-Range': `bytes */${file.size}` }).end();
  response.writeHead(match ? 206 : 200, {
    'Content-Length': end - start + 1, 'Accept-Ranges': 'bytes', 'Content-Type': url.searchParams.get('response-content-type') ?? 'application/octet-stream',
    ...(match && { 'Content-Range': `bytes ${start}-${end}/${file.size}` }),
  });
  if (!file.size) return response.end();
  const source = file.path ? createReadStream(file.path, { start, end }) : Readable.from([file.data.subarray(start, end + 1)]);
  source.pipe(response);
  response.on('close', () => source.destroy());
}

// MARK: The function and the sign-in

const library = createHandler({
  SUPABASE_URL: 'https://fixture.supabase.co', LIBRARY_OWNER: user.id,
  B2_BUCKET: 'films', B2_REGION: 'fixture', B2_KEY_ID: 'fixture', B2_APPLICATION_KEY: 'fixture',
}, async (target, { method = 'GET', headers, body } = {}) => {
  const url = new URL(target);
  if (url.origin === cloud) return storage(method, url, body);
  const person = people.find(({ id }) => headers.Authorization === `Bearer fixture-${id}`);
  if (!person) return new Response('', { status: 401 });
  return Response.json(url.pathname === '/rest/v1/library_members' ? [{ role: person.role }] : publicly(person));
});

function signIn(url, body) {
  const asked = JSON.parse(body), grant = url.searchParams.get('grant_type');
  const person = people.find(({ id, email }) => grant === 'password' ? asked.email === email && asked.password === password : asked.refresh_token === `fixture-${id}`);
  return person ? Response.json({ access_token: `fixture-${person.id}`, refresh_token: `fixture-${person.id}`, expires_in: 3600, user: publicly(person) })
    : Response.json({ msg: 'Invalid login credentials' }, { status: 400 });
}

createServer(async (request, response) => {
  try {
    const url = new URL(request.url, here), parts = [];
    if (url.pathname.startsWith(bucket) && request.method === 'GET') return send(response, url, request.headers.range);
    for await (const part of request) parts.push(part);
    const body = Buffer.concat(parts);
    let answer;
    if (url.pathname.startsWith(bucket)) answer = await storage(request.method, url, body);
    else if (url.pathname === '/auth/v1/token') answer = signIn(url, body);
    else if (url.pathname === '/auth/v1/logout') answer = new Response(null, { status: 204 });
    else answer = await library(new Request(url, { method: request.method, headers: request.headers, ...(body.length && { body }) }));
    const text = (await answer.text()).replaceAll(cloud, here);
    response.writeHead(answer.status, { ...Object.fromEntries(answer.headers), 'Content-Length': Buffer.byteLength(text) }).end(answer.status === 204 ? undefined : text);
  } catch (error) { console.error(error); response.writeHead(500).end(); }
}).listen(port, '127.0.0.1', () => console.log(`Test library with ${files.size} files on ${here}\nSign in with ${password} as\n${people.map(({ email, role }) => `  ${email} (${role})`).join('\n')}`));
