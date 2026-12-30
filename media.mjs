import { extname } from 'node:path';

const mediaTypes = new Map([
  ['.mp4', 'video/mp4'], ['.m4v', 'video/mp4'], ['.mov', 'video/quicktime'],
  ['.mkv', 'video/x-matroska'], ['.webm', 'video/webm'], ['.avi', 'video/x-msvideo'],
  ['.mpeg', 'video/mpeg'], ['.mpg', 'video/mpeg'], ['.ts', 'video/mp2t'], ['.m2ts', 'video/mp2t'],
  ['.3gp', 'video/3gpp'], ['.flv', 'video/x-flv'], ['.wmv', 'video/x-ms-wmv'], ['.ogv', 'video/ogg'],
  ['.jpg', 'image/jpeg'], ['.jpeg', 'image/jpeg'], ['.png', 'image/png'], ['.webp', 'image/webp'],
  ['.gif', 'image/gif'], ['.heic', 'image/heic'], ['.heif', 'image/heif'], ['.avif', 'image/avif'], ['.mp3', 'audio/mpeg'], ['.m4a', 'audio/mp4'],
  ['.wav', 'audio/wav'], ['.ogg', 'audio/ogg'], ['.flac', 'audio/flac'], ['.aac', 'audio/aac'], ['.opus', 'audio/ogg'],
]);
export const contentType = name => mediaTypes.get(extname(name).toLowerCase()) ?? 'application/octet-stream';
