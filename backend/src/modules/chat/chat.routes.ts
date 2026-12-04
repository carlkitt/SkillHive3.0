import type { Deps } from '../../deps.js';
import type { Routes } from '../../http/routes.js';
import { authOf, idParam, parse } from '../../http/validate.js';
import {
  listConversations,
  listMessages,
  markConversationRead,
  messagesQuerySchema,
  respondSchema,
  respondToSessionRequest,
  sendMessage,
  sendMessageSchema,
  startConversation,
  startConversationSchema,
} from './chat.service.js';

/** HiveChat (public listener). Only a conversation's participants can see or touch it. */
export function registerChatRoutes(deps: Deps, routes: Routes): void {
  routes.add({ method: 'get', path: '/conversations', access: 'user' }, async (req, res) => {
    res.json({ conversations: await listConversations(deps, authOf(req).userId) });
  });

  routes.add({ method: 'post', path: '/conversations', access: 'user' }, async (req, res) => {
    const result = await startConversation(deps, authOf(req).userId, parse(startConversationSchema, req.body ?? {}));
    res.status(result.created ? 201 : 200).json({ conversation: result.conversation });
  });

  routes.add({ method: 'get', path: '/conversations/:id/messages', access: 'user' }, async (req, res) => {
    res.json(await listMessages(authOf(req).userId, idParam(req), parse(messagesQuerySchema, req.query)));
  });

  routes.add({ method: 'post', path: '/conversations/:id/messages', access: 'user' }, async (req, res) => {
    const input = parse(sendMessageSchema, req.body ?? {});
    const result = await sendMessage(deps, authOf(req).userId, idParam(req), input);
    res.status(result.created ? 201 : 200).json({ message: result.message });
  });

  routes.add({ method: 'post', path: '/conversations/:id/read', access: 'user' }, async (req, res) => {
    res.json(await markConversationRead(deps, authOf(req).userId, idParam(req)));
  });

  routes.add({ method: 'post', path: '/messages/:id/session-request', access: 'user' }, async (req, res) => {
    const input = parse(respondSchema, req.body ?? {});
    res.json(await respondToSessionRequest(deps, authOf(req).userId, idParam(req), input));
  });
}
