import assert from 'node:assert/strict';
import { test } from 'node:test';
import { connectMusic } from '../r2.mjs';
import { combine } from '../storage.mjs';

const notFound = () => Object.assign(new Error('File not found'), { status: 404 });
function memory() {
  const files = new Map();
  return {
    files,
    list: async prefix => [...files].filter(([key]) => key.startsWith(prefix)).map(([key, size]) => ({ key, size })),
    save: async (key, body) => { files.set(key, body.length); },
    remove: async prefix => { for (const key of [...files.keys()]) if (key.startsWith(prefix)) files.delete(key); },
    read: async key => { if (!files.has(key)) throw notFound(); return { status: 200, size: files.get(key) }; },
  };
}
const save = (store, key, size, declared = size) => store.save(key, Buffer.alloc(size), '', declared);

test('music goes to R2, everything else to the main storage', async () => {
  const main = memory(), music = memory(), store = combine(main, music, 100);
  for (const name of ['a/source/Song.FLAC', 'b/source/film.mkv', 'c/source/photo.jpg', 'a/thumbnail/image.jpg']) await save(store, name, 5);
  assert.deepEqual([...music.files.keys()], ['a/source/Song.FLAC']);
  assert.equal(main.files.size, 3);
  assert.equal((await store.list('')).length, 4);
});

test('music that would pass the free space, or has no known size, goes to the main storage', async () => {
  const main = memory(), music = memory(), store = combine(main, music, 100);
  await save(store, 'a/source/1.mp3', 60);
  await save(store, 'b/source/2.mp3', 40);
  await save(store, 'c/source/3.mp3', 1);
  await save(store, 'd/source/4.mp3', 1, NaN);
  assert.deepEqual([...music.files.keys()], ['a/source/1.mp3', 'b/source/2.mp3']);
  assert.equal((await store.read('c/source/3.mp3')).size, 1);
  await assert.rejects(store.read('x/source/none.mp3'), { status: 404 });
});

test('deleting clears both, and reports a failure in either', async () => {
  const main = memory(), music = memory(), store = combine(main, music, 100);
  await save(store, 'a/source/1.mp3', 5);
  await save(store, 'a/thumbnail/image.jpg', 5);
  await store.remove('a/');
  assert.equal((await store.list('')).length, 0);
  await save(store, 'b/source/1.mp3', 5);
  main.remove = async () => { throw new Error('offline'); };
  await assert.rejects(store.remove('b/'), /offline/);
  assert.equal(music.files.size, 0);
});

test('R2 is optional, but never half set up', () => {
  const settings = { R2_BUCKET: 'music', R2_ENDPOINT: `https://${'a'.repeat(32)}.r2.cloudflarestorage.com`, R2_KEY_ID: 'x', R2_SECRET_KEY: 'y' };
  assert.equal(connectMusic({}), null);
  assert.ok(connectMusic(settings));
  assert.throws(() => connectMusic({ ...settings, R2_SECRET_KEY: '' }));
  assert.throws(() => connectMusic({ ...settings, R2_ENDPOINT: 'http://example.com' }));
});
