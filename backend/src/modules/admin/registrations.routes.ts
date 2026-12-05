import type { Deps } from '../../deps.js';
import { badRequest } from '../../lib/errors.js';
import type { Routes } from '../../http/routes.js';
import { singleTextFile } from '../../http/upload.js';
import { idParam, parse } from '../../http/validate.js';
import { rejectRegistration } from '../registrations/registrations.service.js';
import {
  approveOne,
  approveSchema,
  batchListSchema,
  bulkApprove,
  bulkApproveSchema,
  getRegistration,
  linkRosterEntry,
  linkSchema,
  listBatches,
  listRegistrations,
  registrationListSchema,
  rejectSchema,
  undoBatch,
} from '../registrations/review.service.js';
import {
  createRosterEntry,
  createRosterSchema,
  importOptionsSchema,
  importRoster,
  listRoster,
  ROSTER_TEMPLATE,
  rosterListSchema,
  updateRosterEntry,
  updateRosterSchema,
} from '../registrations/roster.service.js';
import { approveTutorApplication, listTutorApplications, rejectTutorApplication, tutorApplicationListSchema } from '../tutor/applications.service.js';
import { adminContext, adminOnly } from './context.js';

/** Sign-up review, the roster ("Enrolled students") and tutor applications. */
export function registerAdminRegistrationRoutes(deps: Deps, routes: Routes): void {
  routes.add({ method: 'get', path: '/admin/registrations', ...adminOnly }, async (req, res) => {
    res.json(await listRegistrations(deps, parse(registrationListSchema, req.query)));
  });

  // Batches before /:id, so "batches" isn't read as an ID.
  routes.add({ method: 'get', path: '/admin/registrations/batches', ...adminOnly }, async (req, res) => {
    res.json(await listBatches(parse(batchListSchema, req.query)));
  });

  routes.add({ method: 'post', path: '/admin/registrations/batches/:id/undo', ...adminOnly }, async (req, res) => {
    res.json(await undoBatch(deps, idParam(req), adminContext(req)));
  });

  routes.add({ method: 'post', path: '/admin/registrations/bulk-approve', ...adminOnly }, async (req, res) => {
    res.json(await bulkApprove(deps, parse(bulkApproveSchema, req.body ?? {}), adminContext(req)));
  });

  routes.add({ method: 'get', path: '/admin/registrations/:id', ...adminOnly }, async (req, res) => {
    res.json({ registration: await getRegistration(deps, idParam(req)) });
  });

  routes.add({ method: 'post', path: '/admin/registrations/:id/approve', ...adminOnly }, async (req, res) => {
    res.json(await approveOne(deps, idParam(req), parse(approveSchema, req.body ?? {}), adminContext(req)));
  });

  routes.add({ method: 'post', path: '/admin/registrations/:id/reject', ...adminOnly }, async (req, res) => {
    const id = idParam(req);
    const { note } = parse(rejectSchema, req.body ?? {});
    await rejectRegistration(deps, String(id), { ...adminContext(req), note });
    deps.realtime.toAdmins('registrations:changed', { id: String(id) });
    res.json({ registration: await getRegistration(deps, id) });
  });

  routes.add({ method: 'post', path: '/admin/registrations/:id/link', ...adminOnly }, async (req, res) => {
    res.json({ registration: await linkRosterEntry(deps, idParam(req), parse(linkSchema, req.body ?? {}), adminContext(req)) });
  });

  // ------------------------------------------------------------------------------- roster

  routes.add({ method: 'get', path: '/admin/roster', ...adminOnly }, async (req, res) => {
    res.json(await listRoster(parse(rosterListSchema, req.query)));
  });

  routes.add({ method: 'get', path: '/admin/roster/template', ...adminOnly }, (_req, res) => {
    res.attachment('skillhive-roster-template.csv').type('text/csv; charset=utf-8').send(ROSTER_TEMPLATE);
  });

  routes.add({ method: 'post', path: '/admin/roster', ...adminOnly }, async (req, res) => {
    res.status(201).json({ entry: await createRosterEntry(deps, parse(createRosterSchema, req.body ?? {}), adminContext(req)) });
  });

  // multipart: `file` (the CSV), with ?dryRun=true to preview and ?deactivateMissing=true for a full term roster.
  routes.add({ method: 'post', path: '/admin/roster/import', ...adminOnly }, singleTextFile('file'), async (req, res) => {
    if (!req.file) throw badRequest('file_required', 'Choose the roster CSV file to import.');
    const options = parse(importOptionsSchema, req.query);
    res.json({ report: await importRoster(deps, req.file.buffer.toString('utf8'), options, adminContext(req)) });
  });

  routes.add({ method: 'patch', path: '/admin/roster/:id', ...adminOnly }, async (req, res) => {
    res.json({ entry: await updateRosterEntry(deps, idParam(req), parse(updateRosterSchema, req.body ?? {}), adminContext(req)) });
  });

  // ------------------------------------------------------------------- tutor applications

  routes.add({ method: 'get', path: '/admin/tutor-applications', ...adminOnly }, async (req, res) => {
    res.json(await listTutorApplications(parse(tutorApplicationListSchema, req.query)));
  });

  routes.add({ method: 'post', path: '/admin/tutor-applications/:id/approve', ...adminOnly }, async (req, res) => {
    const { note } = parse(approveSchema.pick({ note: true }), req.body ?? {});
    await approveTutorApplication(deps, String(idParam(req)), { ...adminContext(req), note });
    res.json({ status: 'approved' });
  });

  routes.add({ method: 'post', path: '/admin/tutor-applications/:id/reject', ...adminOnly }, async (req, res) => {
    const { note } = parse(rejectSchema, req.body ?? {});
    await rejectTutorApplication(deps, String(idParam(req)), { ...adminContext(req), note });
    res.json({ status: 'rejected' });
  });
}
