import type { Deps } from '../../deps.js';
import type { Routes } from '../../http/routes.js';
import { authOf, idParam, parse } from '../../http/validate.js';
import {
  getSupportConversation,
  listSupportConversations,
  listSupportMessages,
  markSupportRead,
  replySupport,
  supportListSchema,
  supportMessagesSchema,
  supportReplySchema,
} from '../chat/support.service.js';
import {
  announcementListSchema,
  announcementSchema,
  countRecipients,
  listAnnouncements,
  sendAnnouncement,
} from '../notifications/announcements.service.js';
import { adminContext, adminOnly } from './context.js';

/** The Support inbox and announcements. */
export function registerAdminSupportRoutes(deps: Deps, routes: Routes): void {
  routes.add({ method: 'get', path: '/admin/support/conversations', ...adminOnly }, async (req, res) => {
    res.json(await listSupportConversations(deps, parse(supportListSchema, req.query)));
  });

  routes.add({ method: 'get', path: '/admin/support/conversations/:id', ...adminOnly }, async (req, res) => {
    res.json({ conversation: await getSupportConversation(deps, idParam(req)) });
  });

  routes.add({ method: 'get', path: '/admin/support/conversations/:id/messages', ...adminOnly }, async (req, res) => {
    res.json(await listSupportMessages(idParam(req), parse(supportMessagesSchema, req.query)));
  });

  routes.add({ method: 'post', path: '/admin/support/conversations/:id/messages', ...adminOnly }, async (req, res) => {
    const result = await replySupport(deps, authOf(req).userId, idParam(req), parse(supportReplySchema, req.body ?? {}));
    res.status(result.created ? 201 : 200).json(result);
  });

  routes.add({ method: 'post', path: '/admin/support/conversations/:id/read', ...adminOnly }, async (req, res) => {
    res.json(await markSupportRead(deps, authOf(req).userId, idParam(req)));
  });

  routes.add({ method: 'get', path: '/admin/announcements', ...adminOnly }, async (req, res) => {
    res.json(await listAnnouncements(parse(announcementListSchema, req.query)));
  });

  // "This will reach N people": shown before sending.
  routes.add({ method: 'post', path: '/admin/announcements/preview', ...adminOnly }, async (req, res) => {
    res.json({ recipients: await countRecipients(parse(announcementSchema, req.body ?? {})) });
  });

  routes.add({ method: 'post', path: '/admin/announcements', ...adminOnly }, async (req, res) => {
    res.status(201).json({ announcement: await sendAnnouncement(deps, parse(announcementSchema, req.body ?? {}), adminContext(req)) });
  });
}
