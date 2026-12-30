import { DeleteObjectCommand, GetObjectCommand, ListObjectVersionsCommand, ListObjectsV2Command, S3Client } from '@aws-sdk/client-s3';
import { Upload } from '@aws-sdk/lib-storage';

// One private bucket on an S3-compatible service. Set `versioned` when a plain delete only hides a file.
export function bucketStore({ bucket, endpoint, region, accessKeyId, secretAccessKey, versioned }) {
  const client = new S3Client({
    endpoint, region, credentials: { accessKeyId, secretAccessKey },
    forcePathStyle: true,
    requestChecksumCalculation: 'WHEN_REQUIRED',
    responseChecksumValidation: 'WHEN_REQUIRED',
  });
  async function list(prefix) {
    const files = [];
    let token;
    do {
      const page = await client.send(new ListObjectsV2Command({
        Bucket: bucket, Prefix: prefix, ContinuationToken: token,
      }));
      for (const item of page.Contents ?? []) {
        files.push({ key: item.Key, size: item.Size, modified: item.LastModified });
      }
      token = page.NextContinuationToken;
    } while (token);
    return files;
  }
  async function versions(prefix) {
    const found = [];
    let page;
    do {
      page = await client.send(new ListObjectVersionsCommand({
        Bucket: bucket, Prefix: prefix, KeyMarker: page?.NextKeyMarker, VersionIdMarker: page?.NextVersionIdMarker,
      }));
      found.push(...page.Versions ?? [], ...page.DeleteMarkers ?? []);
    } while (page.IsTruncated);
    return found;
  }
  return {
    list,
    async save(key, body, type) {
      await new Upload({
        client,
        params: { Bucket: bucket, Key: key, Body: body, ContentType: type },
      }).done();
    },
    async remove(prefix) {
      const targets = versioned ? await versions(prefix) : (await list(prefix)).map(({ key }) => ({ Key: key }));
      for (const { Key, VersionId } of targets) {
        await client.send(new DeleteObjectCommand({ Bucket: bucket, Key, VersionId }));
      }
    },
    async read(key, range) {
      try {
        const result = await client.send(new GetObjectCommand({ Bucket: bucket, Key: key, Range: range }));
        const headers = {};
        if (result.ContentLength !== undefined) headers['Content-Length'] = result.ContentLength;
        if (result.ContentRange) headers['Content-Range'] = result.ContentRange;
        return { status: result.ContentRange ? 206 : 200, headers, body: result.Body };
      } catch (error) {
        if (error.$metadata?.httpStatusCode === 404) throw Object.assign(new Error('File not found'), { status: 404 });
        if (error.$metadata?.httpStatusCode === 416) return { status: 416, headers: {} };
        throw error;
      }
    },
  };
}
