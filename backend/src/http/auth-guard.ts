import type { Request, RequestHandler } from 'express';
import type { Audience, Deps } from '../deps.js';
import { AppError, forbidden, unauthorized } from '../lib/errors.js';
import type { Role } from '../models/common.js';
import { User } from '../models/user.js';
import { verifyAccessToken } from '../modules/auth/tokens.js';

export interface GuardOptions {
  roles?: readonly Role[];
  allowPasswordChangeRequired: boolean;
}

export interface AuthGuards {
  user(options: GuardOptions): RequestHandler;
  /** Guests pass as guests; a token, when one is sent, is checked exactly as user() checks it. */
  optional(): RequestHandler;
}

const BEARER = /^Bearer\s+(\S+)$/i;

/**
 * Checks the Bearer access token, then the account itself on every request, so a deactivated
 * account or a changed password locks a token out at once instead of after 15 minutes.
 */
export function createAuthGuards(deps: Deps, audience: Audience): AuthGuards {
  async function authenticate(req: Request, token: string, options: GuardOptions): Promise<void> {
    const claims = verifyAccessToken(deps, token, audience);
    const user = await User.findById(claims.userId)
      .select({ roles: 1, status: 1, tokenVersion: 1, mustChangePassword: 1 })
      .lean();
    if (!user || user.status !== 'active' || user.tokenVersion !== claims.tokenVersion) {
      throw unauthorized('Your session has ended. Please log in again.');
    }
    if (user.mustChangePassword && !options.allowPasswordChangeRequired) {
      throw new AppError(403, 'password_change_required', 'Please set a new password before continuing.');
    }
    const roles = user.roles;
    // Everything private on the admin listener is for admins, so a removed role locks out at once.
    if (audience === 'admin' && !roles.includes('admin')) throw forbidden();
    if (options.roles && !options.roles.some((r) => roles.includes(r))) throw forbidden();

    req.auth = { userId: String(user._id), roles };
  }

  return {
    user(options) {
      return async (req, _res, next) => {
        const match = BEARER.exec(req.get('authorization') ?? '');
        if (!match?.[1]) throw unauthorized('Please log in.');
        await authenticate(req, match[1], options);
        next();
      };
    },

    optional() {
      return async (req, _res, next) => {
        // No token at all: a guest. A token that doesn't hold up is still refused (401), so the
        // app renews it rather than quietly getting the guest version of the page.
        const header = req.get('authorization');
        if (header === undefined || header.trim() === '') return next();
        const match = BEARER.exec(header);
        if (!match?.[1]) throw unauthorized('Please log in.');
        await authenticate(req, match[1], { allowPasswordChangeRequired: false });
        next();
      };
    },
  };
}
