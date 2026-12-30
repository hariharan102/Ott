import { bucketStore } from './s3.mjs';

export async function connect() {
  const { B2_BUCKET: bucket, B2_ENDPOINT: endpoint, B2_REGION: region,
    B2_KEY_ID: accessKeyId, B2_APPLICATION_KEY: secretAccessKey } = process.env;
  const host = new URL(endpoint);
  if (!region || !accessKeyId || !secretAccessKey
      || host.href !== `https://s3.${region}.backblazeb2.com/`) {
    throw new Error('Set all B2 settings and use the HTTPS Backblaze endpoint for your region.');
  }
  // A plain delete only hides a file in B2, which goes on billing for it, so every version goes by its ID.
  return bucketStore({ bucket, endpoint, region, accessKeyId, secretAccessKey, versioned: true });
}
