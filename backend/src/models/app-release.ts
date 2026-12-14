import { model, Schema, type InferSchemaType, type Types } from 'mongoose';

/** The builds of the SkillHive app that can update themselves. */
export const RELEASE_PLATFORMS = ['windows', 'android'] as const;
export type ReleasePlatform = (typeof RELEASE_PLATFORMS)[number];

/** What one line of a release did; the app shows each under its own banner. */
export const CHANGE_KINDS = ['feature', 'change', 'fix', 'removal'] as const;
export type ChangeKind = (typeof CHANGE_KINDS)[number];

const changeSchema = new Schema(
  {
    kind: { type: String, enum: CHANGE_KINDS, required: true },
    /** The screen it lands on ("Wallet", "HiveChat"), or null when it is the whole app. */
    area: { type: String, trim: true, maxlength: 40, default: null },
    summary: { type: String, required: true, trim: true, maxlength: 240 },
  },
  { _id: false },
);

/**
 * A build of the SkillHive app that installed apps are offered: the Windows installer or the
 * Android APK. The file is on the server's disk (RELEASES_DIR/<id>.exe or .apk); its SHA-256 is
 * measured here when it arrives, and the app refuses a download that doesn't match it.
 */
const appReleaseSchema = new Schema(
  {
    platform: { type: String, enum: RELEASE_PLATFORMS, required: true },
    /** major.minor.patch, as in pubspec.yaml. */
    version: { type: String, required: true, match: /^\d+\.\d+\.\d+$/ },
    /** The +N after it in pubspec.yaml (Android's versionCode), or null when it wasn't given. */
    build: {
      type: Number,
      default: null,
      min: 0,
      validate: { validator: (v: number | null) => v === null || Number.isInteger(v), message: '{PATH} must be a whole number' },
    },
    /** The name the app saves it under, e.g. SkillHive-Setup-2.0.1.exe. */
    file: { type: String, required: true },
    sha256: { type: String, required: true, match: /^[0-9a-f]{64}$/ },
    size: { type: Number, required: true, min: 1 },
    /** One line about the release as a whole, shown above its list of changes. */
    notes: { type: String, trim: true, maxlength: 500, default: '' },
    changes: { type: [changeSchema], default: [] },
    publishedBy: { type: Schema.Types.ObjectId, ref: 'User', required: true },
    /** The newest by this, per platform, is the build offered. */
    publishedAt: { type: Date, required: true },
  },
  { collection: 'app_releases' },
);

appReleaseSchema.index({ platform: 1, publishedAt: -1 });

export type AppReleaseDoc = InferSchemaType<typeof appReleaseSchema> & { _id: Types.ObjectId };
export const AppRelease = model('AppRelease', appReleaseSchema);
