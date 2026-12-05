import type { Deps } from '../../deps.js';
import type { Routes } from '../../http/routes.js';
import { parse } from '../../http/validate.js';
import { getAnalytics } from './analytics.service.js';
import { auditListSchema, listAuditLogs } from './audit-logs.service.js';
import { adminContext, adminOnly } from './context.js';
import { getDashboard } from './dashboard.service.js';
import { dateRangeSchema } from './range.js';
import { buildReport, reportQuerySchema } from './reports.service.js';

/** Dashboard, analytics, reports and the audit trail. */
export function registerAdminInsightRoutes(deps: Deps, routes: Routes): void {
  routes.add({ method: 'get', path: '/admin/dashboard', ...adminOnly }, async (_req, res) => {
    res.json(await getDashboard(deps));
  });

  routes.add({ method: 'get', path: '/admin/analytics', ...adminOnly }, async (req, res) => {
    res.json(await getAnalytics(deps, parse(dateRangeSchema, req.query)));
  });

  // kind: summary | topups | cashouts | bookings | honey-ledger | users
  routes.add({ method: 'get', path: '/admin/reports/:kind', ...adminOnly }, async (req, res) => {
    const file = await buildReport(deps, String(req.params['kind']), parse(reportQuerySchema, req.query), adminContext(req));
    res
      .set({
        'Content-Type': file.contentType,
        'Cache-Control': 'no-store',
        'X-Report-Rows': String(file.rows),
        'X-Report-Truncated': String(file.truncated),
      })
      .attachment(file.filename)
      .send(file.body);
  });

  routes.add({ method: 'get', path: '/admin/audit-logs', ...adminOnly }, async (req, res) => {
    res.json(await listAuditLogs(deps, parse(auditListSchema, req.query)));
  });
}
