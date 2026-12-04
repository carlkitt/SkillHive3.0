import type { Role } from '../models/common.js';

export interface AuthContext {
  userId: string;
  roles: Role[];
}

declare global {
  // eslint-disable-next-line @typescript-eslint/no-namespace
  namespace Express {
    interface Request {
      /** Set by the auth guard on private routes. */
      auth?: AuthContext;
    }
  }
}
