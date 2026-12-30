import assert from 'node:assert/strict';
import { test } from 'node:test';
import { createHandler } from '../supabase/functions/library/handler.js';

const me = '00000000-0000-4000-8000-000000000001', friend = '00000000-0000-4000-8000-000000000002', stranger = '00000000-0000-4000-8000-000000000003', helper = '00000000-0000-4000-8000-000000000004', file = '00000000-0000-4000-8000-00000000000a';
const environment = { SUPABASE_URL: 'https://fixture.supabase.co', LIBRARY_OWNER: me, B2_BUCKET: 'films', B2_REGION: 'eu-central-003', B2_KEY_ID: 'key', B2_APPLICATION_KEY: 'top-secret' };
const roles = { [me]: 'admin', [friend]: 'viewer', [stranger]: 'none', [helper]: 'admin' };
const objects = [`${me}/${file}/source/Tom &amp; Ann.mkv`, `${me}/${file}/thumbnail/image.jpg`, `${me}/not-an-id/source/a.mp4`, `${me}/00000000-0000-4000-8000-00000000000b/source/me.jpg`, `${me}/00000000-0000-4000-8000-00000000000c/source/passport.pdf`];

function library(settings = {}, calls = []) {
  const handle = createHandler({ ...environment, ...settings }, async (target, { method, body, headers } = {}) => {
    const url = new URL(target);
    if (url.host === 'fixture.supabase.co') {
      const user = { 'Bearer mine': me, 'Bearer friend': friend, 'Bearer stranger': stranger, 'Bearer helper': helper }[headers.Authorization];
      if (url.pathname === '/rest/v1/library_members') {
        if (settings.broken) return new Response('', { status: 500 });
        assert.equal(url.searchParams.get('user_id'), 'eq.' + user);
        return Response.json(settings.noRow ? [] : [{ role: roles[user] }]);
      }
      if (url.pathname === '/rest/v1/songs') {
        calls.push({ table: method, query: Object.fromEntries(url.searchParams), body, as: headers.Authorization });
        return method === 'GET' ? Response.json(settings.songs ?? []) : new Response(null, { status: 201 });
      }
      if (settings.busy) return new Response('', { status: 429 });
      return user ? Response.json({ id: user }) : new Response('', { status: 401 });
    }
    calls.push({ method: method ?? 'GET', host: url.host, path: decodeURIComponent(url.pathname), query: Object.fromEntries(url.searchParams), body });
    if (url.searchParams.has('uploads')) return new Response('<UploadId>up-1</UploadId>');
    if (url.searchParams.has('versions')) return new Response(`<IsTruncated>false</IsTruncated><Version><Key>personal-library/${me}/${file}/source/a.mkv</Key><VersionId>v1</VersionId></Version><DeleteMarker><Key>personal-library/${me}/${file}/source/a.mkv</Key><VersionId>v2</VersionId></DeleteMarker>`);
    if (url.host.endsWith('r2.cloudflarestorage.com') && url.searchParams.has('list-type')) return new Response((settings.music ?? []).filter(([key]) => `personal-library/${key}`.startsWith(url.searchParams.get('prefix'))).map(([key, size = 5]) => `<Contents><Key>personal-library/${key}</Key><LastModified>2026-12-01T10:00:00.000Z</LastModified><Size>${size}</Size></Contents>`).join(''));
    if (url.searchParams.has('list-type')) return new Response(objects.map(key => `<Contents><Key>personal-library/${key}</Key><LastModified>2026-12-01T10:00:00.000Z</LastModified><Size>5</Size></Contents>`).join(''));
    return new Response('');
  });
  return async (route, { as = 'mine', body } = {}) => {
    const [method, path] = route.split(' ');
    const response = await handle(new Request('https://x.test/library' + path, { method, body, headers: { apikey: 'public', ...(as && { Authorization: 'Bearer ' + as }) } }));
    return { status: response.status, ...(await response.json()) };
  };
}

test('only people who were let in get in', async () => {
  const ask = library();
  assert.equal((await ask('GET /files')).status, 200);
  assert.equal((await ask('GET /files', { as: null })).status, 401);
  assert.equal((await ask('GET /files', { as: 'forged' })).status, 401);
  assert.equal((await ask('GET /files', { as: 'stranger' })).status, 403);
  assert.equal((await library({ noRow: true })('GET /files')).status, 403);
  assert.equal((await library({ broken: true })('GET /files')).status, 503);
  assert.throws(() => library({ LIBRARY_OWNER: '' }));
  assert.throws(() => library({ B2_APPLICATION_KEY: '' }));
});

test('files are listed with their names, types and thumbnails', async () => {
  const { files } = await library()('GET /files');
  assert.equal(files.length, 3);
  assert.deepEqual(files.slice(0, 1), [{ id: file, name: 'Tom & Ann.mkv', size: 5, modified: '2026-12-01T10:00:00.000Z', type: 'video/x-matroska', thumbnail: '2026-12-01T10:00:00.000Z' }]);
});

test('links stay inside the person’s own folder and never carry the key', async () => {
  const ask = library();
  const { url } = await ask(`GET /link?id=${file}&name=a%20film.mkv`);
  assert.match(url, new RegExp(`^https://s3\\.eu-central-003\\.backblazeb2\\.com/films/personal-library/${me}/${file}/source/a%20film\\.mkv\\?`));
  assert.ok(!url.includes('top-secret'));
  for (const bad of [`id=${file}&name=..`, `id=${file}&name=..%2F..%2Fa`, `id=..&name=a.mkv`, `id=${file}`]) assert.equal((await ask('GET /link?' + bad)).status, 400, bad);
});

test('a large film is sent in parts, a small file in one piece', async () => {
  const calls = [], ask = library({}, calls);
  const small = await ask('POST /upload', { body: JSON.stringify({ name: 'a.txt', size: 5 }) });
  assert.equal(small.urls.length, 1); assert.equal(small.uploadId, undefined); assert.equal(calls.length, 0);
  const large = await ask('POST /upload', { body: JSON.stringify({ name: 'a.mkv', size: 5_480_000_000 }) });
  assert.equal(large.urls.length, 110); assert.equal(large.uploadId, 'up-1');
  assert.equal(new URL(large.urls[109]).searchParams.get('partNumber'), '110');
  assert.equal((await ask('POST /upload/finish', { body: JSON.stringify({ id: large.id, name: 'a.mkv', uploadId: 'up-1', tags: ['"<x>"'] }) })).status, 400);
  assert.equal((await ask('POST /upload/finish', { body: JSON.stringify({ id: large.id, name: 'a.mkv', uploadId: 'up-1', tags: ['"abc"'] }) })).status, 200);
  assert.match(calls.at(-1).body, /<PartNumber>1<\/PartNumber><ETag>"abc"<\/ETag>/);
  for (const size of [-1, 1.5, '5', 2e12]) assert.equal((await ask('POST /upload', { body: JSON.stringify({ name: 'a', size }) })).status, 400);
});

test('deleting removes every version, and only of that file', async () => {
  const calls = [];
  assert.equal((await library({}, calls)(`DELETE /file?id=${file}`)).status, 200);
  assert.equal(calls[0].query.prefix, `personal-library/${me}/${file}/`);
  assert.deepEqual(calls.slice(1).map(({ method, query }) => [method, query.versionId]), [['DELETE', 'v1'], ['DELETE', 'v2']]);
  assert.equal((await library()('DELETE /file?id=')).status, 400);
});

test('a viewer watches the films, and can do nothing else', async () => {
  const calls = [], ask = library({}, calls), as = 'friend', body = JSON.stringify({ name: 'a.mkv', size: 5, id: file, uploadId: 'up-1', tags: ['"a"'] });
  const list = await ask('GET /files', { as });
  assert.equal(list.admin, false);
  assert.deepEqual(list.files.map(({ name }) => name), ['Tom & Ann.mkv']);
  assert.match((await ask(`GET /link?id=${file}&name=a.mkv`, { as })).url, new RegExp(`/personal-library/${me}/${file}/source/a\\.mkv`));
  for (const name of ['me.jpg', 'passport.pdf']) assert.equal((await ask(`GET /link?id=${file}&name=${name}`, { as })).status, 403, name);
  calls.length = 0;
  for (const route of ['POST /upload', 'POST /upload/finish', 'POST /upload/stop', `PUT /thumbnail?id=${file}`]) assert.equal((await ask(route, { as, body })).status, 403, route);
  for (const route of [`DELETE /file?id=${file}`, `DELETE /thumbnail?id=${file}`]) assert.equal((await ask(route, { as })).status, 403, route);
  assert.equal(calls.length, 0, 'The storage must not even be asked.');
});

test('a second admin looks after the same library', async () => {
  const ask = library(), as = 'helper';
  assert.equal((await ask('GET /files', { as })).admin, true);
  assert.match((await ask('POST /upload', { as, body: JSON.stringify({ name: 'a.mkv', size: 5 }) })).urls[0], new RegExp(`/personal-library/${me}/`));
});

// MARK: Music

const r2 = { R2_BUCKET: 'songs', R2_ENDPOINT: `https://${'a'.repeat(32)}.r2.cloudflarestorage.com`, R2_KEY_ID: 'music-key', R2_SECRET_KEY: 'music-secret' };
const other = '00000000-0000-4000-8000-00000000000b';
const music = [[`${me}/${file}/source/one.mp3`], [`${me}/${file}/thumbnail/image.jpg`], [`${me}/${other}/source/two.flac`]];

test('songs come with their names and covers, for listeners too', async () => {
  const songs = [{ id: file, title: 'One', artist: 'Ann', album: 'First', track: 1, year: 2020, seconds: 61.5 }], calls = [];
  const list = await library({ ...r2, music, songs }, calls)('GET /music/files', { as: 'friend' });
  assert.equal(list.status, 200); assert.equal(list.admin, false);
  assert.deepEqual(list.files.map(({ name, song }) => [name, song?.title ?? null]), [['one.mp3', 'One'], ['two.flac', null]]);
  assert.match(list.files[0].cover, new RegExp(`^https://a{32}\\.r2\\.cloudflarestorage\\.com/songs/personal-library/${me}/${file}/thumbnail/image\\.jpg\\?.*auto`));
  assert.equal(list.files[1].cover, null);
  assert.ok(!JSON.stringify(list).includes('music-secret'));
  assert.ok(calls.filter(call => call.table).every(call => call.as === 'Bearer friend'), 'The table is asked as the person, not as an owner.');
});

test('a listener hears songs and changes nothing', async () => {
  const calls = [], ask = library({ ...r2, music }, calls), as = 'friend', body = JSON.stringify({ name: 'a.mp3', size: 5, title: 'x' });
  assert.match((await ask(`GET /music/link?id=${file}&name=one.mp3`, { as })).url, /r2\.cloudflarestorage\.com/);
  calls.length = 0;
  for (const route of ['POST /music/upload', 'POST /music/upload/finish', `PUT /music/about?id=${file}`, `PUT /music/thumbnail?id=${file}`]) assert.equal((await ask(route, { as, body })).status, 403, route);
  assert.equal((await ask(`DELETE /music/file?id=${file}`, { as })).status, 403);
  assert.equal(calls.length, 0);
  assert.equal((await ask('GET /music/files', { as: 'stranger' })).status, 403);
});

test('only music is added, and only while it fits the free space', async () => {
  const upload = (settings, name, size = 5) => library({ ...r2, ...settings })('POST /music/upload', { body: JSON.stringify({ name, size }) });
  assert.match((await upload({}, 'a.mp3')).urls[0], /r2\.cloudflarestorage\.com\/songs\//);
  assert.equal((await upload({}, 'a.mkv')).status, 415);
  assert.equal((await upload({ music: [[`${me}/${file}/source/big.flac`, 8_999_999_999]] }, 'a.mp3')).status, 413);
});

test('what a song is called is kept as given, within limits', async () => {
  const calls = [], ask = library(r2, calls);
  assert.equal((await ask(`PUT /music/about?id=${file}`, { body: JSON.stringify({ title: ' One ', artist: '', album: 'a'.repeat(400), track: 2.5, year: 2020, seconds: 61.5, id: other }) })).status, 200);
  const row = JSON.parse(calls[0].body);
  assert.deepEqual({ ...row, album: row.album.length }, { id: file, title: 'One', artist: null, album: 300, track: null, year: 2020, seconds: 61.5 });
});

test('deleting a song removes its file, its cover and its name, and no other', async () => {
  const calls = [];
  assert.equal((await library({ ...r2, music }, calls)(`DELETE /music/file?id=${file}`)).status, 200);
  assert.deepEqual(calls.filter(call => call.method === 'DELETE').map(call => call.path), music.slice(0, 2).map(([key]) => `/songs/personal-library/${key}`));
  assert.deepEqual(calls.filter(call => call.table === 'DELETE').map(call => call.query.id), [`eq.${file}`]);
});

test('films work without the music storage, and a busy sign-in signs nobody out', async () => {
  assert.equal((await library()('GET /files')).status, 200);
  assert.equal((await library()('GET /music/files')).status, 503);
  assert.equal((await library({ busy: true })('GET /files')).status, 503);
});
