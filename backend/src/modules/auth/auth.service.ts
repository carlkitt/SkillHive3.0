import type { Types } from 'mongoose';
import { z } from 'zod';
import type { Audience, Deps } from '../../deps.js';
import { AppError, badRequest, forbidden, unauthorized } from '../../lib/errors.js';
import type { Role } from '../../models/common.js';
import { Registration } from '../../models/registration.js';
import { User } from '../../models/user.js';
import { recordAudit } from '../audit/audit.service.js';
import { track } from '../gamification/missions.service.js';
import { toSelfUser, type SelfUser } from '../users/presenter.js';
import { burnPasswordCheck, hashPassword, passwordSchema, verifyPassword } from './passwords.js';
import {
  issueRefreshToken,
  revokeAllRefreshTokens,
  revokeRefreshFamily,
  rotateRefreshToken,
  type ClientMeta,
} from './refresh-tokens.js';
import { signAccessToken } from './tokens.js';

export interface SessionTokens {
  accessToken: string;
  accessTokenExpiresAt: string;
  refreshToken: string;
  refreshTokenExpiresAt: string;
}

// Usernames are not checked against the sign-up pattern here: imported v1 accounts may differ.
export const loginSchema = z.object({
  username: z.string().trim().toLowerCase().min(1, 'Enter your username.').max(60),
  password: z.string().min(1, 'Enter your password.').max(200),
});

export const refreshSchema = z.object({ refreshToken: z.string().min(20).max(200) });

export const changePasswordSchema = z.object({
  currentPassword: z.string().min(1, 'Enter your current password.').max(200),
  newPassword: passwordSchema,
});

const invalidCredentials = () => new AppError(401, 'invalid_credentials', 'Wrong username or password.');

async function startSession(
  deps: Deps,
  user: { _id: Types.ObjectId; tokenVersion: number },
  audience: Audience,
  meta: ClientMeta,
  family?: string,
): Promise<SessionTokens> {
  const access = signAccessToken(deps, { id: String(user._id), tokenVersion: user.tokenVersion }, audience);
  const refresh = await issueRefreshToken(deps, user._id, audience, meta, family);
  return {
    accessToken: access.token,
    accessTokenExpiresAt: access.expiresAt.toISOString(),
    refreshToken: refresh.token,
    refreshTokenExpiresAt: refresh.expiresAt.toISOString(),
  };
}

/** The SkillHive app is for learners and tutors; the admin app for admins. Nobody signs in as "system". */
function canUseAudience(roles: Role[], audience: Audience): boolean {
  return audience === 'admin' ? roles.includes('admin') : roles.includes('learner') || roles.includes('tutor');
}

/**
 * When no account has this username, a sign-up may: with the right password, say it is still
 * waiting or was rejected (and why). Otherwise the answer is the same as a wrong password, after
 * the same bcrypt work, so neither message nor timing reveals which usernames exist.
 */
async function explainMissingAccount(deps: Deps, username: string, password: string): Promise<never> {
  const reg = await Registration.findOne({ username, status: { $in: ['pending', 'rejected'] } })
    .sort({ createdAt: -1 })
    .select('+passwordHash')
    .lean();
  if (reg && (await verifyPassword(password, reg.passwordHash))) {
    if (reg.status === 'pending') {
      throw new AppError(403, 'registration_pending', 'Your sign-up is still waiting for review. Please check back later.', {
        submittedAt: reg.createdAt.toISOString(),
      });
    }
    throw new AppError(403, 'registration_rejected', 'Your sign-up was not approved. You can fix the details and sign up again.', {
      note: reg.review?.note ?? undefined,
    });
  }
  if (!reg) await burnPasswordCheck(password, deps.config.auth.bcryptRounds);
  throw invalidCredentials();
}

export async function login(
  deps: Deps,
  audience: Audience,
  input: z.infer<typeof loginSchema>,
  meta: ClientMeta,
): Promise<SessionTokens & { user: SelfUser }> {
  const user = await User.findOne({ username: input.username }).select('+passwordHash').lean();
  if (!user) return explainMissingAccount(deps, input.username, input.password);
  const roles = user.roles;

  // Staff-only accounts don't exist on the internet-facing listener: their passwords are never
  // checked there, so the public API can't be used to guess an admin's password.
  if (audience === 'app' && !canUseAudience(roles, 'app')) {
    await burnPasswordCheck(input.password, deps.config.auth.bcryptRounds);
    throw invalidCredentials();
  }
  if (!(await verifyPassword(input.password, user.passwordHash))) throw invalidCredentials();

  // Only someone who knows the password learns the account's state.
  if (user.status !== 'active') {
    throw new AppError(403, 'account_deactivated', 'This account has been deactivated. Contact support if this is a mistake.');
  }
  if (!canUseAudience(roles, audience)) throw forbidden('This account cannot sign in to the admin app.');

  const now = deps.now();
  await User.updateOne({ _id: user._id }, { $set: { lastLoginAt: now } });
  const tokens = await startSession(deps, user, audience, meta);
  if (audience === 'admin') {
    await recordAudit({ actor: user._id, actorRoles: roles, action: 'auth.admin_login', ...meta });
  } else {
    await track(deps, user._id, 'login');
  }
  return { ...tokens, user: toSelfUser({ ...user, lastLoginAt: now }) };
}

/** Swaps a refresh token for a new pair. The account is checked again, so a deactivated user is out. */
export async function refreshSession(
  deps: Deps,
  audience: Audience,
  refreshToken: string,
  meta: ClientMeta,
): Promise<SessionTokens> {
  const { userId, refresh } = await rotateRefreshToken(deps, refreshToken, audience, meta);
  const user = await User.findById(userId).select({ status: 1, tokenVersion: 1, roles: 1 }).lean();
  if (!user || user.status !== 'active' || !canUseAudience(user.roles, audience)) {
    await revokeRefreshFamily(deps, refresh.token);
    throw unauthorized('Your session has ended. Please log in again.');
  }
  const access = signAccessToken(deps, { id: String(user._id), tokenVersion: user.tokenVersion }, audience);
  // The app stays signed in with refresh tokens, so a refresh is also "logged in today".
  if (audience === 'app') await track(deps, user._id, 'login');
  return {
    accessToken: access.token,
    accessTokenExpiresAt: access.expiresAt.toISOString(),
    refreshToken: refresh.token,
    refreshTokenExpiresAt: refresh.expiresAt.toISOString(),
  };
}

export async function logout(deps: Deps, refreshToken: string): Promise<void> {
  await revokeRefreshFamily(deps, refreshToken);
}

/**
 * Sets a new password and signs out every other device: the token version moves on (old access
 * tokens stop working at once) and every refresh token is revoked. This device gets a new session.
 */
export async function changePassword(
  deps: Deps,
  audience: Audience,
  userId: string,
  input: z.infer<typeof changePasswordSchema>,
  meta: ClientMeta,
): Promise<SessionTokens & { user: SelfUser }> {
  const current = await User.findById(userId).select('+passwordHash').lean();
  if (!current) throw unauthorized();
  if (!(await verifyPassword(input.currentPassword, current.passwordHash))) {
    // 400, not 401: the session is fine, the typed password isn't.
    throw badRequest('wrong_password', 'Your current password is incorrect.');
  }
  if (input.currentPassword === input.newPassword) {
    throw badRequest('password_unchanged', 'Choose a new password that is different from the current one.');
  }

  const passwordHash = await hashPassword(input.newPassword, deps.config.auth.bcryptRounds);
  const user = await User.findOneAndUpdate(
    { _id: userId, tokenVersion: current.tokenVersion },
    { $set: { passwordHash, mustChangePassword: false }, $inc: { tokenVersion: 1 } },
    { returnDocument: 'after' },
  ).lean();
  if (!user) throw unauthorized('Your session has ended. Please log in again.');

  await revokeAllRefreshTokens(deps, user._id, 'password_changed');
  deps.realtime.disconnectUser(String(user._id));
  await recordAudit({
    actor: user._id,
    actorRoles: user.roles,
    action: 'auth.password_changed',
    target: { kind: 'user', id: user._id },
    ...meta,
  });
  const tokens = await startSession(deps, user, audience, meta);
  return { ...tokens, user: toSelfUser(user) };
}
