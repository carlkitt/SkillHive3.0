import type { Request } from 'express';
import { authOf, clientMeta } from '../../http/validate.js';
import type { ClientMeta } from '../auth/refresh-tokens.js';

/** Route access for the admin listener's admin pages. */
export const adminOnly = { access: 'roles', roles: ['admin'] } as const;

/** Who did it and from where: every admin action is audited with both. */
export interface AdminContext {
  adminId: string;
  meta: ClientMeta;
}

export function adminContext(req: Request): AdminContext {
  return { adminId: authOf(req).userId, meta: clientMeta(req) };
}
