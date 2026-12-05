import type { Deps } from '../../deps.js';
import type { Routes } from '../../http/routes.js';
import { singleImage } from '../../http/upload.js';
import { idParam, parse } from '../../http/validate.js';
import { auditPoints } from '../gamification/points.service.js';
import {
  adminCashoutListSchema,
  adminMarkPaid,
  adminRejectCashout,
  adminTopupListSchema,
  cashoutSummary,
  getAdminCashout,
  getAdminTopup,
  listAdminCashouts,
  listAdminTopups,
  recheckTopup,
} from '../wallet/admin-money.service.js';
import { markPaidSchema, rejectCashoutSchema } from '../wallet/cashouts.service.js';
import { auditLedger } from '../wallet/wallet.service.js';
import { adminContext, adminOnly } from './context.js';

/** Top-ups, cash-outs and the ledger audit. */
export function registerAdminMoneyRoutes(deps: Deps, routes: Routes): void {
  routes.add({ method: 'get', path: '/admin/topups', ...adminOnly }, async (req, res) => {
    res.json(await listAdminTopups(deps, parse(adminTopupListSchema, req.query)));
  });

  routes.add({ method: 'get', path: '/admin/topups/:ref', ...adminOnly }, async (req, res) => {
    res.json({ topup: await getAdminTopup(String(req.params['ref'])) });
  });

  routes.add({ method: 'post', path: '/admin/topups/:ref/recheck', ...adminOnly }, async (req, res) => {
    res.json({ topup: await recheckTopup(deps, String(req.params['ref']), adminContext(req)) });
  });

  routes.add({ method: 'get', path: '/admin/cashouts', ...adminOnly }, async (req, res) => {
    res.json(await listAdminCashouts(deps, parse(adminCashoutListSchema, req.query)));
  });

  routes.add({ method: 'get', path: '/admin/cashouts/summary', ...adminOnly }, async (_req, res) => {
    res.json(await cashoutSummary(deps));
  });

  routes.add({ method: 'get', path: '/admin/cashouts/:id', ...adminOnly }, async (req, res) => {
    res.json({ cashout: await getAdminCashout(deps, idParam(req)) });
  });

  // multipart: gcashReference, and the receipt screenshot as `receipt`.
  routes.add({ method: 'post', path: '/admin/cashouts/:id/mark-paid', ...adminOnly }, singleImage('receipt'), async (req, res) => {
    const id = idParam(req);
    const input = parse(markPaidSchema, req.body ?? {});
    res.json({ cashout: await adminMarkPaid(deps, id, input, req.file?.buffer, adminContext(req)) });
  });

  routes.add({ method: 'post', path: '/admin/cashouts/:id/reject', ...adminOnly }, async (req, res) => {
    res.json({ cashout: await adminRejectCashout(deps, idParam(req), parse(rejectCashoutSchema, req.body ?? {}), adminContext(req)) });
  });

  // Rebuilds every wallet and points balance from its ledger; anything listed is drift.
  routes.add({ method: 'get', path: '/admin/ledger-audit', ...adminOnly }, async (_req, res) => {
    const [honey, points] = [await auditLedger(), await auditPoints()];
    res.json({ checkedAt: deps.now().toISOString(), honey, points: { drift: points }, clean: honey.drift.length === 0 && points.length === 0 });
  });
}
