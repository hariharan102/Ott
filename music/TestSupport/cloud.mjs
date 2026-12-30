// Runs the real cloud function (supabase/functions/library) with stand-ins for Supabase and for both storages, in memory.
// Nothing here reads .env, reaches the network or touches a real bucket.
//   FIXTURE_MUSIC=<folder> FIXTURE_FILMS=<folder> node music/TestSupport/cloud.mjs
// The music folder may hold songs.json, {"file name": {"title": …, "artist": …}}, and a JPEG beside each song as its cover.
// NEW_ROLE is what a new account starts as (viewer), CONFIRM=1 asks for its email to be confirmed, LIFE is how long a sign-in lasts.
import { createHash, randomUUID } from 'node:crypto';
import { createReadStream, existsSync, readdirSync, readFileSync, statSync } from 'node:fs';
import { createServer } from 'node:http';
import { join } from 'node:path';
import { Readable } from 'node:stream';
import { createHandler } from '../../supabase/functions/library/handler.js';

const port = Number(process.env.PORT ?? 8793), here = `http://127.0.0.1:${port}`, password = 'local-fixture-password';
const owner = '00000000-0000-4000-8000-000000000001';
const people = [
  { id: owner, email: 'one@example.test', password, role: 'admin' },
  { id: '00000000-0000-4000-8000-000000000002', email: 'friend@example.test', password, role: 'viewer' },
  { id: '00000000-0000-4000-8000-000000000003', email: 'stranger@example.test', password, role: 'none' },
];
const clouds = { 'https://s3.fixture.backblazeb2.com': '/films/', [`https://${'a'.repeat(32)}.r2.cloudflarestorage.com`]: '/songs/' };

const files = new Map(), uploads = new Map(), songs = new Map();
const idFor = name => createHash('md5').update(name).digest('hex').replace(/^(.{8})(.{4})(.{4})(.{4})(.{12})$/, '$1-$2-$3-$4-$5');
function fill(bucket, folder) {
  if (!folder) return;
  const about = existsSync(join(folder, 'songs.json')) ? JSON.parse(readFileSync(join(folder, 'songs.json'))) : {};
  readdirSync(folder).filter(name => !/\.(jpg|json)$/.test(name)).forEach((name, at) => {
    const id = idFor(name), path = join(folder, name), cover = path.replace(/\.[^.]+$/, '.jpg'), modified = new Date(Date.now() - at * 60_000);
    files.set(`${bucket}personal-library/${owner}/${id}/source/${name}`, { path, size: statSync(path).size, modified });
    if (existsSync(cover)) files.set(`${bucket}personal-library/${owner}/${id}/thumbnail/image.jpg`, { path: cover, size: statSync(cover).size, modified });
    if (about[name]) songs.set(id, { id, title: null, artist: null, album: null, track: null, year: null, seconds: null, ...about[name] });
  });
}
fill('/songs/', process.env.FIXTURE_MUSIC);
fill('/films/', process.env.FIXTURE_FILMS);

const escape = text => text.replace(/[&<>]/g, letter => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;' })[letter]);
async function storage(method, url, body) {
  const key = decodeURIComponent(url.pathname), query = url.searchParams, start = key.replace(/\/?$/, '/') + (query.get('prefix') ?? '');
  const found = () => [...files].filter(([name]) => name.startsWith(start)).map(([name, file]) => [escape(name.slice(name.indexOf('/', 1) + 1)), file]);
  if (query.has('list-type')) return new Response(found().map(([name, file]) => `<Contents><Key>${name}</Key><LastModified>${file.modified.toISOString()}</LastModified><Size>${file.size}</Size></Contents>`).join(''));
  if (query.has('versions')) return new Response(found().map(([name]) => `<Version><Key>${name}</Key><VersionId>1</VersionId></Version>`).join(''));
  if (query.has('uploads')) { const id = randomUUID(); uploads.set(id, []); return new Response(`<UploadId>${id}</UploadId>`); }
  const upload = uploads.get(query.get('uploadId')), put = data => files.set(key, { data, size: data.length, modified: new Date() });
  if (method === 'PUT') {
    const data = Buffer.from(body);
    if (upload) upload[Number(query.get('partNumber')) - 1] = data; else put(data);
    return new Response('', { headers: { ETag: `"${createHash('md5').update(data).digest('hex')}"` } });
  }
  if (method === 'POST') { put(Buffer.concat(upload)); return new Response('<Done/>'); }
  if (method === 'DELETE') { files.delete(key); return new Response(''); }
  throw new Error('Unexpected storage request.');
}

function serve(response, url, range) {
  const file = files.get(decodeURIComponent(url.pathname));
  if (!file) return response.writeHead(404).end();
  const match = /^bytes=(\d+)-(\d*)$/.exec(range ?? ''), start = match ? Number(match[1]) : 0, end = match?.[2] ? Math.min(Number(match[2]), file.size - 1) : file.size - 1;
  response.writeHead(match ? 206 : 200, {
    'Content-Length': end - start + 1, 'Accept-Ranges': 'bytes', 'Content-Type': url.searchParams.get('response-content-type') ?? 'application/octet-stream',
    ...(match && { 'Content-Range': `bytes ${start}-${end}/${file.size}` }),
  });
  const source = file.path ? createReadStream(file.path, { start, end }) : Readable.from([file.data.subarray(start, end + 1)]);
  source.pipe(response);
  response.on('close', () => source.destroy());
}

function table(person, method, url, body) {
  const allowed = method === 'GET' ? ['admin', 'viewer'] : ['admin'];
  if (!allowed.includes(person.role)) return method === 'GET' ? Response.json([]) : new Response('', { status: 403 });
  if (method === 'GET') return Response.json(Number(url.searchParams.get('offset')) ? [] : [...songs.values()]);
  if (method === 'POST') { const row = JSON.parse(body); songs.set(row.id, row); } else songs.delete(url.searchParams.get('id').slice(3));
  return new Response(null, { status: 204 });
}

const library = createHandler({
  SUPABASE_URL: 'https://fixture.supabase.co', LIBRARY_OWNER: owner, B2_BUCKET: 'films', B2_REGION: 'fixture', B2_KEY_ID: 'fixture', B2_APPLICATION_KEY: 'fixture',
  R2_BUCKET: 'songs', R2_ENDPOINT: Object.keys(clouds)[1], R2_KEY_ID: 'fixture', R2_SECRET_KEY: 'fixture',
}, async (target, { method = 'GET', headers, body } = {}) => {
  const url = new URL(target);
  if (clouds[url.origin]) return storage(method, url, body);
  const person = people.find(({ id }) => headers.Authorization === `Bearer access-${id}`);
  if (!person) return new Response('', { status: 401 });
  if (url.pathname === '/rest/v1/songs') return table(person, method, url, body);
  return Response.json(url.pathname === '/rest/v1/library_members' ? [{ role: person.role }] : { id: person.id, email: person.email });
});

const tokens = ({ id, email }) => Response.json({ access_token: `access-${id}`, refresh_token: `refresh-${id}`, expires_in: Number(process.env.LIFE ?? 3600), user: { id, email } });
function signIn(url, asked) {
  const person = people.find(one => url.searchParams.get('grant_type') === 'password' ? one.email === asked.email && one.password === asked.password : `refresh-${one.id}` === asked.refresh_token);
  return person ? tokens(person) : Response.json({ msg: 'Invalid login credentials', error_code: 'invalid_credentials' }, { status: 400 });
}
function signUp(asked) {
  if (people.some(({ email }) => email === asked.email)) return Response.json({ msg: 'User already registered', error_code: 'user_already_exists' }, { status: 422 });
  if (asked.password.length < 6) return Response.json({ msg: 'Password should be at least 6 characters.', error_code: 'weak_password' }, { status: 422 });
  const person = { ...asked, id: randomUUID(), role: process.env.NEW_ROLE ?? 'viewer' };
  people.push(person);
  return process.env.CONFIRM ? Response.json({ id: person.id, email: person.email }) : tokens(person);
}

createServer(async (request, response) => {
  try {
    const url = new URL(request.url, here), stored = /^\/(films|songs)\//.test(url.pathname), parts = [];
    if (stored && request.method === 'GET') return serve(response, url, request.headers.range);
    for await (const part of request) parts.push(part);
    const body = Buffer.concat(parts);
    let answer;
    if (stored) answer = await storage(request.method, url, body);
    else if (url.pathname === '/auth/v1/token') answer = signIn(url, JSON.parse(body));
    else if (url.pathname === '/auth/v1/signup') answer = signUp(JSON.parse(body));
    else if (url.pathname === '/auth/v1/logout') answer = new Response(null, { status: 204 });
    else answer = await library(new Request(url, { method: request.method, headers: request.headers, ...(body.length && { body }) }));
    const text = Object.keys(clouds).reduce((text, cloud) => text.replaceAll(cloud, here), await answer.text());
    response.writeHead(answer.status, { ...Object.fromEntries(answer.headers), ...(answer.status !== 204 && { 'Content-Length': Buffer.byteLength(text) }) }).end(answer.status === 204 ? undefined : text);
  } catch (error) { console.error(error); response.writeHead(500).end(); }
}).listen(port, '127.0.0.1', () => console.log(`Test cloud on ${here} with ${files.size} files. Sign in with ${password} as ${people.map(({ email, role }) => `${email} (${role})`).join(', ')}`));
