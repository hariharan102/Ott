import { bucketStore } from './s3.mjs';

/** The music bucket, or null when no R2 setting is filled in. */
export function connectMusic(environment = process.env) {
  const { R2_BUCKET: bucket, R2_ENDPOINT: endpoint, R2_KEY_ID: accessKeyId, R2_SECRET_KEY: secretAccessKey } = environment;
  const settings = [bucket, endpoint, accessKeyId, secretAccessKey];
  if (!settings.some(Boolean)) return null;
  if (!settings.every(Boolean) || !/^https:\/\/[0-9a-f]{32}(\.eu)?\.r2\.cloudflarestorage\.com\/?$/.test(endpoint)) {
    throw new Error('Set all R2 settings and use the HTTPS endpoint of your Cloudflare account, or leave them all empty.');
  }
  // R2 keeps no old versions, so a plain delete is permanent.
  return bucketStore({ bucket, endpoint, region: 'auto', accessKeyId, secretAccessKey, versioned: false });
}
