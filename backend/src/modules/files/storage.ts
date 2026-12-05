import { mkdir, rename, rm, writeFile } from 'node:fs/promises';
import path from 'node:path';
import sharp from 'sharp';
import { AppError, badRequest } from '../../lib/errors.js';
import { randomToken } from '../../lib/crypto.js';

export const FILE_KINDS = ['avatars', 'ids', 'receipts', 'shop'] as const;
export type FileKind = (typeof FILE_KINDS)[number];

export interface ImagePreset {
  kind: FileKind;
  width: number;
  height: number;
  /** cover: crop to fill (avatars) · inside: shrink to fit, keep everything (ID photos, receipts, shop art). */
  fit: 'cover' | 'inside';
  quality: number;
}

export const IMAGE_PRESETS = {
  avatar: { kind: 'avatars', width: 512, height: 512, fit: 'cover', quality: 82 },
  idPhoto: { kind: 'ids', width: 1600, height: 1600, fit: 'inside', quality: 85 },
  receipt: { kind: 'receipts', width: 1600, height: 2400, fit: 'inside', quality: 85 },
  // Borders and badges drawn over the hexagon avatar; WebP keeps their transparency.
  shopItem: { kind: 'shop', width: 512, height: 512, fit: 'inside', quality: 90 },
} as const satisfies Record<string, ImagePreset>;

const ACCEPTED_FORMATS = new Set(['jpeg', 'png', 'webp']);
// Names we generate: 16 random bytes in base64url (22 characters) + .webp. Anything else is refused.
const STORED_NAME = /^[A-Za-z0-9_-]{22}\.webp$/;
// Refuse "decompression bomb" images before decoding them fully.
const MAX_INPUT_PIXELS = 40_000_000;

/**
 * Uploaded images on the server's disk. Every image is decoded and re-encoded, which proves it
 * really is an image and drops its metadata (phone photos carry GPS location in EXIF).
 * Paths stored in MongoDB look like "avatars/<random>.webp".
 */
export class FileStorage {
  readonly root: string;

  constructor(uploadsDir: string) {
    this.root = path.resolve(uploadsDir);
  }

  async saveImage(input: Buffer, preset: ImagePreset): Promise<string> {
    let output: Buffer;
    try {
      const image = sharp(input, { limitInputPixels: MAX_INPUT_PIXELS });
      const { format, width = 0, height = 0 } = await image.metadata();
      if (!format || !ACCEPTED_FORMATS.has(format) || !width || !height) throw notAnImage();
      // cover: always a square crop, never enlarged · inside: shrink to fit, never enlarged.
      const size =
        preset.fit === 'cover'
          ? { width: Math.min(preset.width, width, height), height: Math.min(preset.height, width, height) }
          : { width: preset.width, height: preset.height };
      output = await image
        .rotate() // apply the EXIF orientation before the metadata is dropped
        .resize({ ...size, fit: preset.fit, withoutEnlargement: true })
        .webp({ quality: preset.quality })
        .toBuffer();
    } catch (err) {
      if (err instanceof AppError) throw err;
      throw notAnImage();
    }

    const name = `${randomToken(16)}.webp`;
    const dir = path.join(this.root, preset.kind);
    await mkdir(dir, { recursive: true });
    // Write then rename, so a crash never leaves a half-written file under the final name.
    const temp = path.join(dir, `.${name}.tmp`);
    await writeFile(temp, output, { flag: 'wx' });
    await rename(temp, path.join(dir, name));
    return `${preset.kind}/${name}`;
  }

  /** The absolute path of a stored "kind/name", or null when it isn't a name we could have made. */
  resolve(stored: string): string | null {
    const [kind, name, ...rest] = stored.split('/');
    if (rest.length > 0 || !kind || !name) return null;
    if (!(FILE_KINDS as readonly string[]).includes(kind) || !STORED_NAME.test(name)) return null;
    return path.join(this.root, kind, name);
  }

  /** Deletes a stored file; missing files and empty values are ignored. */
  async remove(stored: string | null | undefined): Promise<void> {
    if (!stored) return;
    const file = this.resolve(stored);
    if (file) await rm(file, { force: true });
  }
}

function notAnImage(): AppError {
  return badRequest('invalid_image', 'That file is not a supported image. Please use a JPEG, PNG or WebP photo.');
}
