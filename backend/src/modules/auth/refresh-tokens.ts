import type { Types } from 'mongoose';
import type { Audience, Deps } from '../../deps.js';
import { AppError, unauthorized } from '../../lib/errors.js';
import { randomId, randomToken, sha256 } from '../../lib/crypto.js';
import { RefreshToken } from '../../models/refresh-token.js';
import { recordAudit } from '../audit/audit.service.js';

export interface ClientMeta {
  ip?: string;
  userAgent?: string;
}

export interface IssuedRefreshToken {
  token: string;
  expiresAt: Date;
  id: Types.ObjectId;
}

function expiryFrom(deps: Deps): Date {
  return new Date(deps.now().getTime() + deps.config.auth.refreshTtlDays * 24 * 60 * 60 * 1000);
}

/** Starts a new login family (or continues `family` when rotating). Only the hash is stored. */
export async function issueRefreshToken(
  deps: Deps,
  userId: Types.ObjectId | string,
  audience: Audience,
  meta: ClientMeta,
  family: string = randomId(),
): Promise<IssuedRefreshToken> {
  const token = randomToken(32);
  const expiresAt = expiryFrom(deps);
  const [doc] = await RefreshToken.create([
    { user: userId, tokenHash: sha256(token), family, audience, expiresAt, ...meta },
  ]);
  return { token, expiresAt, id: doc!._id };
}

/**
 * Swaps a refresh token for a new one in the same family. The swap is a single atomic claim,
 * so a token works exactly once. Presenting a token that was already swapped means it was
 * copied: the whole family is revoked and the user must log in again on that device.
 */
export async function rotateRefreshToken(
  deps: Deps,
  token: string,
  audience: Audience,
  meta: ClientMeta,
): Promise<{ userId: Types.ObjectId; refresh: IssuedRefreshToken }> {
  const now = deps.now();
  const tokenHash = sha256(token);

  const claimed = await RefreshToken.findOneAndUpdate(
    { tokenHash, audience, usedAt: null, revokedAt: null, expiresAt: { $gt: now } },
    { $set: { usedAt: now } },
  ).lean();

  if (!claimed) {
    const seen = await RefreshToken.findOne({ tokenHash, audience }).lean();
    if (seen && seen.expiresAt > now && (seen.usedAt || seen.revokedAt) && seen.revokeReason !== 'logout') {
      await RefreshToken.updateMany(
        { family: seen.family, revokedAt: null },
        { $set: { revokedAt: now, revokeReason: 'reuse_detected' } },
      );
      await recordAudit({
        actor: seen.user,
        action: 'auth.refresh_reuse_detected',
        target: { kind: 'user', id: seen.user },
        details: { family: seen.family },
        ...meta,
      });
      deps.logger.warn({ userId: String(seen.user), family: seen.family }, 'refresh token reuse detected');
      throw new AppError(401, 'session_revoked', 'For your safety this session was signed out. Please log in again.');
    }
    throw unauthorized('Your session has ended. Please log in again.');
  }

  const refresh = await issueRefreshToken(deps, claimed.user, audience, meta, claimed.family);
  await RefreshToken.updateOne({ _id: claimed._id }, { $set: { replacedBy: refresh.id } });
  return { userId: claimed.user, refresh };
}

/** Logs one device out: revokes the family the token belongs to. Unknown tokens are ignored. */
export async function revokeRefreshFamily(deps: Deps, token: string): Promise<void> {
  const doc = await RefreshToken.findOne({ tokenHash: sha256(token) }).lean();
  if (!doc) return;
  await RefreshToken.updateMany(
    { family: doc.family, revokedAt: null },
    { $set: { revokedAt: deps.now(), revokeReason: 'logout' } },
  );
}

/** Logs a user out everywhere (password change, deactivation). */
export async function revokeAllRefreshTokens(deps: Deps, userId: Types.ObjectId | string, reason: string): Promise<void> {
  await RefreshToken.updateMany({ user: userId, revokedAt: null }, { $set: { revokedAt: deps.now(), revokeReason: reason } });
}
