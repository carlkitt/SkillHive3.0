import { model, Schema, type InferSchemaType, type Types } from 'mongoose';

/**
 * One row per refresh token (only its SHA-256 is stored). Tokens of one login form a family;
 * using an already-rotated token revokes the whole family (theft detection).
 */
const refreshTokenSchema = new Schema(
  {
    user: { type: Schema.Types.ObjectId, ref: 'User', required: true },
    tokenHash: { type: String, required: true },
    family: { type: String, required: true },
    audience: { type: String, enum: ['app', 'admin'], required: true },
    expiresAt: { type: Date, required: true },
    usedAt: { type: Date },
    replacedBy: { type: Schema.Types.ObjectId, ref: 'RefreshToken' },
    revokedAt: { type: Date },
    revokeReason: { type: String },
    ip: { type: String },
    userAgent: { type: String },
  },
  { collection: 'refreshTokens', timestamps: { createdAt: true, updatedAt: false } },
);

refreshTokenSchema.index({ tokenHash: 1 }, { unique: true });
refreshTokenSchema.index({ family: 1 });
refreshTokenSchema.index({ user: 1 });
// MongoDB deletes rows once they expire.
refreshTokenSchema.index({ expiresAt: 1 }, { expireAfterSeconds: 0 });

export type RefreshTokenDoc = InferSchemaType<typeof refreshTokenSchema> & { _id: Types.ObjectId };
export const RefreshToken = model('RefreshToken', refreshTokenSchema);
