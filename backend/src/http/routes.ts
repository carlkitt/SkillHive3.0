import { Router, type RequestHandler } from 'express';
import type { Role } from '../models/common.js';
import type { AuthGuards } from './auth-guard.js';

export type HttpMethod = 'get' | 'post' | 'put' | 'patch' | 'delete';

export interface RouteSpec {
  method: HttpMethod;
  path: string;
  /**
   * public: anyone, never signed in · optional: anyone; a signed-in user's token is checked and
   * read (req.auth), for pages that add "yours" to what guests see · user: any signed-in user ·
   * roles: signed-in with one of `roles`.
   */
  access: 'public' | 'optional' | 'user' | 'roles';
  roles?: readonly Role[];
  /** Lets an account flagged "must change password" through (only change-password and /me). */
  allowPasswordChangeRequired?: boolean;
}

export interface RouteInfo extends RouteSpec {
  fullPath: string;
}

/**
 * Registers routes and records each one with its access level, so tests can walk the table
 * and prove that every private route rejects anonymous requests.
 */
export class Routes {
  readonly router = Router();

  constructor(
    private readonly prefix: string,
    private readonly registry: RouteInfo[],
    private readonly guards: AuthGuards,
  ) {}

  add(spec: RouteSpec, ...handlers: RequestHandler[]): void {
    const guard: RequestHandler[] = [];
    if (spec.access === 'user') {
      guard.push(this.guards.user({ allowPasswordChangeRequired: spec.allowPasswordChangeRequired ?? false }));
    } else if (spec.access === 'optional') {
      guard.push(this.guards.optional());
    } else if (spec.access === 'roles') {
      if (!spec.roles?.length) throw new Error(`Route ${spec.path} has access "roles" but no roles`);
      guard.push(this.guards.user({ roles: spec.roles, allowPasswordChangeRequired: false }));
    }
    this.router[spec.method](spec.path, ...guard, ...handlers);
    this.registry.push({ ...spec, fullPath: `${this.prefix}${spec.path}` });
  }
}
