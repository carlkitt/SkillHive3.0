import multer from 'multer';

export const MAX_IMAGE_BYTES = 5 * 1024 * 1024;

/**
 * Accepts one optional image in `field`, kept in memory (max 5 MB) so it can be checked and
 * re-encoded before anything touches the disk. Text fields arrive in req.body as strings.
 */
export function singleImage(field: string) {
  return multer({
    storage: multer.memoryStorage(),
    limits: { fileSize: MAX_IMAGE_BYTES, files: 1, fields: 30, fieldSize: 10 * 1024 },
  }).single(field);
}
