import { createHash } from 'node:crypto';
import { readFileSync, readdirSync, statSync } from 'node:fs';
import { join } from 'node:path';
import { Readable } from 'node:stream';

const root = 'personal-library/00000000-0000-4000-8000-000000000001/';
const uuid = name => createHash('md5').update(name).digest('hex').replace(/^(.{8})(.{4})(.{4})(.{4})(.{12})$/, '$1-$2-$3-$4-$5');

export async function connect() {
  const files = new Map();
  const folder = process.env.FIXTURE_MEDIA;
  for (const name of folder ? readdirSync(folder) : []) {
    files.set(root + uuid(name) + '/source/' + name, { data: readFileSync(join(folder, name)), modified: statSync(join(folder, name)).mtime });
  }
  return {
    list: async prefix => [...files].filter(([key]) => key.startsWith(prefix))
      .map(([key, { data, modified }]) => ({ key, size: data.length, modified })),
    async save(key, body) {
      const parts = [];
      if (Buffer.isBuffer(body)) parts.push(body);
      else for await (const part of body) parts.push(part);
      files.set(key, { data: Buffer.concat(parts), modified: new Date() });
    },
    remove: async prefix => { for (const key of [...files.keys()]) if (key.startsWith(prefix)) files.delete(key); },
    async read(key, range) {
      const file = files.get(key);
      if (!file) throw Object.assign(new Error('File not found'), { status: 404 });
      const total = file.data.length;
      const match = /^bytes=(\d+)-(\d*)$/.exec(range ?? '');
      if (!match) return { status: 200, headers: { 'Content-Length': total }, body: Readable.from([file.data]) };
      const start = Number(match[1]), end = Math.min(match[2] ? Number(match[2]) : total - 1, total - 1);
      if (start > end) return { status: 416, headers: {} };
      return {
        status: 206, body: Readable.from([file.data.subarray(start, end + 1)]),
        headers: { 'Content-Length': end - start + 1, 'Content-Range': `bytes ${start}-${end}/${total}` },
      };
    },
  };
}
