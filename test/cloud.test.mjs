import assert from 'node:assert/strict';
import { test } from 'node:test';
import { createHandler } from '../supabase/functions/library/handler.js';

const me = '00000000-0000-4000-8000-000000000001', other = '00000000-0000-4000-8000-000000000002', file = '00000000-0000-4000-8000-00000000000a';
const environment = { SUPABASE_URL: 'https://fixture.supabase.co', LIBRARY_USERS: me, B2_BUCKET: 'films', B2_REGION: 'eu-central-003', B2_KEY_ID: 'key', B2_APPLICATION_KEY: 'top-secret' };
const objects = [`${me}/${file}/source/Tom &amp; Ann.mkv`, `${me}/${file}/thumbnail/image.jpg`, `${me}/not-an-id/source/a.mp4`];

function library(settings = {}, calls = []) {
  const handle = createHandler({ ...environment, ...settings }, async (target, { method, body, headers } = {}) => {
    const url = new URL(target);
    if (url.host === 'fixture.supabase.co') {
      const user = { 'Bearer mine': me, 'Bearer theirs': other }[headers.Authorization];
      return user ? Response.json({ id: user }) : new Response('', { status: 401 });
    }
    calls.push({ method: method ?? 'GET', path: decodeURIComponent(url.pathname), query: Object.fromEntries(url.searchParams), body });
    if (url.searchParams.has('uploads')) return new Response('<UploadId>up-1</UploadId>');
    if (url.searchParams.has('versions')) return new Response(`<IsTruncated>false</IsTruncated><Version><Key>personal-library/${me}/${file}/source/a.mkv</Key><VersionId>v1</VersionId></Version><DeleteMarker><Key>personal-library/${me}/${file}/source/a.mkv</Key><VersionId>v2</VersionId></DeleteMarker>`);
    if (url.searchParams.has('list-type')) return new Response(objects.map(key => `<Contents><Key>personal-library/${key}</Key><LastModified>2026-12-01T10:00:00.000Z</LastModified><Size>5</Size></Contents>`).join(''));
    return new Response('');
  });
  return async (route, { as = 'mine', body } = {}) => {
    const [method, path] = route.split(' ');
    const response = await handle(new Request('https://x.test/library' + path, { method, body, headers: { apikey: 'public', ...(as && { Authorization: 'Bearer ' + as }) } }));
    return { status: response.status, ...(await response.json()) };
  };
}

test('only the chosen accounts get in', async () => {
  const ask = library();
  assert.equal((await ask('GET /files')).status, 200);
  assert.equal((await ask('GET /files', { as: null })).status, 401);
  assert.equal((await ask('GET /files', { as: 'forged' })).status, 401);
  assert.equal((await ask('GET /files', { as: 'theirs' })).status, 403);
  assert.equal((await library({ LIBRARY_USERS: '' })('GET /files')).status, 403);
  assert.throws(() => library({ B2_APPLICATION_KEY: '' }));
});

test('files are listed with their names, types and thumbnails', async () => {
  const { files } = await library()('GET /files');
  assert.deepEqual(files, [{ id: file, name: 'Tom & Ann.mkv', size: 5, modified: '2026-12-01T10:00:00.000Z', type: 'video/x-matroska', thumbnail: '2026-12-01T10:00:00.000Z' }]);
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
