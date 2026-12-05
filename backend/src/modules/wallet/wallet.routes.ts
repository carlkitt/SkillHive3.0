import type { Request } from 'express';
import type { Deps } from '../../deps.js';
import type { RateLimits } from '../../http/rate-limit.js';
import type { Routes } from '../../http/routes.js';
import { authOf, idParam, pageSchema, parse } from '../../http/validate.js';
import { sendStoredFile } from '../files/files.routes.js';
import {
  cashoutListSchema,
  gcashAccountSchema,
  getCashoutAccount,
  listCashouts,
  ownReceiptPath,
  requestCashout,
  requestCashoutSchema,
  setCashoutAccount,
  tutorSummary,
} from './cashouts.service.js';
import { createTopup, createTopupSchema, getTopup, listPendingTopups, topupOptions } from './topups.service.js';
import { getWallet, listTransactions } from './wallet.service.js';

const context = (req: Request) => ({ ip: req.ip, userAgent: req.get('user-agent') });

/**
 * Honey wallet, GCash top-ups and tutor cash-outs (public listener). Everything is the caller's
 * own: there is no way to name another user's wallet, top-up or cash-out here.
 */
export function registerWalletRoutes(deps: Deps, routes: Routes, limits: RateLimits): void {
  const tutorOnly = { access: 'roles', roles: ['tutor'] } as const;

  routes.add({ method: 'get', path: '/wallet', access: 'user' }, async (req, res) => {
    const userId = authOf(req).userId;
    res.json({ wallet: await getWallet(userId), topups: topupOptions(deps), pendingTopups: await listPendingTopups(deps, userId) });
  });

  routes.add({ method: 'get', path: '/wallet/transactions', access: 'user' }, async (req, res) => {
    res.json(await listTransactions(authOf(req).userId, parse(pageSchema, req.query)));
  });

  routes.add({ method: 'post', path: '/wallet/topups', access: 'user' }, async (req, res) => {
    const input = parse(createTopupSchema, req.body ?? {});
    res.status(201).json({ topup: await createTopup(deps, authOf(req).userId, input) });
  });

  routes.add({ method: 'get', path: '/wallet/topups/:ref', access: 'user' }, async (req, res) => {
    res.json({ topup: await getTopup(deps, authOf(req).userId, String(req.params['ref'])) });
  });

  routes.add({ method: 'get', path: '/cashouts/account', ...tutorOnly }, async (req, res) => {
    res.json(await getCashoutAccount(deps, authOf(req).userId));
  });

  // Checks the password, so it gets the stricter limit.
  routes.add({ method: 'put', path: '/cashouts/account', ...tutorOnly }, limits.auth, async (req, res) => {
    const input = parse(gcashAccountSchema, req.body ?? {});
    res.json(await setCashoutAccount(deps, authOf(req).userId, input, context(req)));
  });

  routes.add({ method: 'post', path: '/cashouts', ...tutorOnly }, async (req, res) => {
    const input = parse(requestCashoutSchema, req.body ?? {});
    res.status(201).json({ cashout: await requestCashout(deps, authOf(req).userId, input) });
  });

  routes.add({ method: 'get', path: '/cashouts', ...tutorOnly }, async (req, res) => {
    res.json(await listCashouts(authOf(req).userId, parse(cashoutListSchema, req.query)));
  });

  // The GCash receipt an admin attached when paying one of the tutor's own cash-outs.
  routes.add({ method: 'get', path: '/cashouts/:id/receipt', ...tutorOnly }, async (req, res, next) => {
    sendStoredFile(deps, await ownReceiptPath(authOf(req).userId, idParam(req)), res, next);
  });

  routes.add({ method: 'get', path: '/tutor/summary', ...tutorOnly }, async (req, res) => {
    res.json(await tutorSummary(deps, authOf(req).userId));
  });
}
