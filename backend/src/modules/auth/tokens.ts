import jwt from 'jsonwebtoken';
import type { Audience, Deps } from '../../deps.js';
import { AppError, unauthorized } from '../../lib/errors.js';

const ISSUER = 'skillhive';

export interface AccessClaims {
  userId: string;
  tokenVersion: number;
}

const seconds = (date: Date) => Math.floor(date.getTime() / 1000);

/** A short-lived (15 min by default) HS256 access token, scoped to one app via `aud`. */
export function signAccessToken(
  deps: Deps,
  user: { id: string; tokenVersion: number },
  audience: Audience,
): { token: string; expiresAt: Date } {
  const issuedAt = seconds(deps.now());
  const ttl = deps.config.auth.accessTtlMinutes * 60;
  const token = jwt.sign({ tv: user.tokenVersion, iat: issuedAt }, deps.config.auth.accessSecret, {
    algorithm: 'HS256',
    expiresIn: ttl,
    issuer: ISSUER,
    audience,
    subject: user.id,
  });
  return { token, expiresAt: new Date((issuedAt + ttl) * 1000) };
}

export function verifyAccessToken(deps: Deps, token: string, audience: Audience): AccessClaims {
  let payload: string | jwt.JwtPayload;
  try {
    payload = jwt.verify(token, deps.config.auth.accessSecret, {
      algorithms: ['HS256'],
      issuer: ISSUER,
      audience,
      clockTimestamp: seconds(deps.now()),
    });
  } catch (err) {
    if (err instanceof jwt.TokenExpiredError) {
      throw new AppError(401, 'token_expired', 'Your session has expired. Please log in again.');
    }
    throw unauthorized('Please log in again.');
  }
  if (typeof payload === 'string' || typeof payload.sub !== 'string' || typeof payload['tv'] !== 'number') {
    throw unauthorized('Please log in again.');
  }
  return { userId: payload.sub, tokenVersion: payload['tv'] };
}
