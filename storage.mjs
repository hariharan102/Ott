import { connect as connectBackblaze } from './backblaze.mjs';
import { contentType } from './media.mjs';
import { connectMusic } from './r2.mjs';

// R2 is free up to 10 GB for the whole Cloudflare account. The gap is for the account's other buckets.
export const musicLimit = 9e9;

const isMusic = key => key.includes('/source/') && contentType(key).startsWith('audio/');

/** Music goes to R2 while it fits the free space. Everything else, thumbnails included, goes to Backblaze. */
export function combine(main, music, limit = musicLimit) {
  if (!music) return main;
  async function fits(size) {
    if (!Number.isSafeInteger(size)) return false;
    const used = (await music.list('')).reduce((sum, file) => sum + file.size, 0);
    return used + size <= limit;
  }
  return {
    list: async prefix => (await Promise.all([main.list(prefix), music.list(prefix)])).flat(),
    async save(key, body, type, size) {
      const store = isMusic(key) && await fits(size) ? music : main;
      await store.save(key, body, type);
    },
    // Both are tried even if one fails, and the failure is still reported.
    async remove(prefix) {
      const results = await Promise.allSettled([main.remove(prefix), music.remove(prefix)]);
      const failed = results.find(({ status }) => status === 'rejected');
      if (failed) throw failed.reason;
    },
    async read(key, range) {
      if (!isMusic(key)) return main.read(key, range);
      try {
        return await music.read(key, range);
      } catch (error) {
        if (error.status !== 404) throw error;
        return main.read(key, range);
      }
    },
  };
}

export const connect = async () => combine(await connectBackblaze(), connectMusic());
