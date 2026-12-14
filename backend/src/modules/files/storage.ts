import { mkdir, rename, rm, writeFile } from 'node:fs/promises';
import path from 'node:path';
import sharp, { type OutputInfo, type Sharp } from 'sharp';
import { AppError, badRequest } from '../../lib/errors.js';
import { randomToken } from '../../lib/crypto.js';

export const FILE_KINDS = ['avatars', 'ids', 'receipts', 'shop', 'sessions'] as const;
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
// Session pictures come in two sizes under one random name: <name>-card.webp and <name>-full.webp.
const SESSION_PICTURE_NAME = /^[A-Za-z0-9_-]{22}-(card|full)\.webp$/;
export const SESSION_PICTURE_SIZES = ['card', 'full'] as const;
export type SessionPictureSize = (typeof SESSION_PICTURE_SIZES)[number];

/**
 * Session pictures (FEED_PLAN): the feed and lists load the card size, only the full-screen
 * viewer the full one. Both keep the picture's shape. The card is sized by its width, which is
 * what a feed card fills; tall pictures are trimmed when shown, never when stored.
 */
const SESSION_PICTURE_PRESETS = {
  card: { width: 1080, height: 2160, quality: 78 },
  full: { width: 2048, height: 2048, quality: 82 },
} as const satisfies Record<SessionPictureSize, { width: number; height: number; quality: number }>;

export interface SavedSessionPicture {
  /** The random part of both file names. */
  name: string;
  /** Of the full-size file; the card has the same shape. */
  width: number;
  height: number;
  /** Main colour as #rrggbb, painted while the picture loads. */
  color: string;
}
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
      const { image, width, height } = await openImage(input);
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
    await this.write(preset.kind, name, output);
    return `${preset.kind}/${name}`;
  }

  /**
   * Saves a session picture in both sizes (upright, as WebP, with no metadata) and says its shape
   * and main colour. removeSessionPicture(name) deletes both again.
   */
  async saveSessionPicture(input: Buffer): Promise<SavedSessionPicture> {
    let outputs: Record<SessionPictureSize, { data: Buffer; info: OutputInfo }>;
    let color: string;
    try {
      await openImage(input);
      const render = (size: SessionPictureSize) => {
        const preset = SESSION_PICTURE_PRESETS[size];
        return sharp(input, { limitInputPixels: MAX_INPUT_PIXELS })
          .rotate() // upright from the photo's rotation flag, before the metadata is dropped
          .resize({ width: preset.width, height: preset.height, fit: 'inside', withoutEnlargement: true })
          .webp({ quality: preset.quality })
          .toBuffer({ resolveWithObject: true });
      };
      const [card, full] = await Promise.all([render('card'), render('full')]);
      outputs = { card, full };
      const { dominant } = await sharp(card.data).stats();
      color = `#${[dominant.r, dominant.g, dominant.b].map((c) => c.toString(16).padStart(2, '0')).join('')}`;
    } catch (err) {
      if (err instanceof AppError) throw err;
      throw notAnImage();
    }

    const name = randomToken(16);
    try {
      for (const size of SESSION_PICTURE_SIZES) await this.write('sessions', `${name}-${size}.webp`, outputs[size].data);
    } catch (err) {
      await this.removeSessionPicture(name);
      throw err;
    }
    return { name, width: outputs.full.info.width, height: outputs.full.info.height, color };
  }

  /** Deletes both sizes of a session picture; missing files are ignored. */
  async removeSessionPicture(name: string): Promise<void> {
    await Promise.all(SESSION_PICTURE_SIZES.map((size) => this.remove(`sessions/${name}-${size}.webp`)));
  }

  /** Writes then renames, so a crash never leaves a half-written file under the final name. */
  private async write(kind: FileKind, name: string, data: Buffer): Promise<void> {
    const dir = path.join(this.root, kind);
    await mkdir(dir, { recursive: true });
    const temp = path.join(dir, `.${name}.tmp`);
    await writeFile(temp, data, { flag: 'wx' });
    await rename(temp, path.join(dir, name));
  }

  /** The absolute path of a stored "kind/name", or null when it isn't a name we could have made. */
  resolve(stored: string): string | null {
    const [kind, name, ...rest] = stored.split('/');
    if (rest.length > 0 || !kind || !name) return null;
    if (!(FILE_KINDS as readonly string[]).includes(kind)) return null;
    if (!(kind === 'sessions' ? SESSION_PICTURE_NAME : STORED_NAME).test(name)) return null;
    return path.join(this.root, kind, name);
  }

  /** Deletes a stored file; missing files and empty values are ignored. */
  async remove(stored: string | null | undefined): Promise<void> {
    if (!stored) return;
    const file = this.resolve(stored);
    if (file) await rm(file, { force: true });
  }
}

/** Opens an upload as an image we accept (JPEG, PNG or WebP of a sane size), or refuses it. */
async function openImage(input: Buffer): Promise<{ image: Sharp; width: number; height: number }> {
  const image = sharp(input, { limitInputPixels: MAX_INPUT_PIXELS });
  const { format, width = 0, height = 0 } = await image.metadata();
  if (!format || !ACCEPTED_FORMATS.has(format) || !width || !height) throw notAnImage();
  return { image, width, height };
}

function notAnImage(): AppError {
  return badRequest('invalid_image', 'That file is not a supported image. Please use a JPEG, PNG or WebP photo.');
}
