import multer from 'multer';

export const MAX_IMAGE_BYTES = 5 * 1024 * 1024;
/** Uploads of any kind are refused above this size (images and CSV files alike). */
export const MAX_UPLOAD_BYTES = MAX_IMAGE_BYTES;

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

/** One optional text file (a CSV import) in `field`, in memory, at most 5 MB. Never written to disk. */
export function singleTextFile(field: string) {
  return multer({
    storage: multer.memoryStorage(),
    limits: { fileSize: MAX_UPLOAD_BYTES, files: 1, fields: 10, fieldSize: 1024 },
  }).single(field);
}
