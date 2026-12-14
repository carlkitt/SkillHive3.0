import path from 'node:path';
import type { Types } from 'mongoose';
import type { ReleasePlatform } from '../../models/app-release.js';

/** The file each platform's build is: the Inno Setup installer, or the APK. */
export const PLATFORM_EXTENSIONS: Record<ReleasePlatform, string> = { windows: '.exe', android: '.apk' };

/**
 * Where published app builds live on the server's disk (RELEASES_DIR). Each is stored under its
 * release's id, never under a name that came from the uploader, so publishing the same file name
 * twice can't overwrite anything.
 */
export class ReleaseStore {
  readonly root: string;

  constructor(releasesDir: string) {
    this.root = path.resolve(releasesDir);
  }

  /** Where an upload is written while it is checked (same drive, so it can be moved into place). */
  get incoming(): string {
    return path.join(this.root, '.incoming');
  }

  pathOf(release: { _id: Types.ObjectId; platform: ReleasePlatform }): string {
    return path.join(this.root, `${release._id.toString()}${PLATFORM_EXTENSIONS[release.platform]}`);
  }
}
