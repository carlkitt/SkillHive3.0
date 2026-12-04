import type { Server as HttpServer } from 'node:http';
import { Server } from 'socket.io';
import type { Audience, Deps } from '../deps.js';
import { AppError } from '../lib/errors.js';
import { User } from '../models/user.js';
import { verifyAccessToken } from '../modules/auth/tokens.js';
import { announcePresence, relayTyping } from '../modules/chat/chat.service.js';
import { rooms, type HiveServer, type SocketData } from './realtime.js';

/**
 * Socket.IO on one listener. The access token is checked on connect, with the same account
 * checks as the HTTP guard; each socket joins its user's room (and "admins" on the admin listener).
 * Clients connect with `io(url, { auth: { token } })`.
 */
export function attachSocketServer(httpServer: HttpServer, deps: Deps, audience: Audience): HiveServer {
  const origins = deps.config.server.corsOrigins;
  const io: HiveServer = new Server(httpServer, {
    serveClient: false,
    cors: { origin: origins.length > 0 ? origins : false },
  });

  io.use((socket, next) => {
    authenticate(deps, audience, socket.handshake.auth).then(
      (data) => {
        socket.data = data;
        next();
      },
      (err: unknown) => {
        if (!(err instanceof AppError)) deps.logger.error({ err }, 'socket auth failed');
        // The client sees err.message and err.data in its connect_error handler.
        const failure = new Error(err instanceof AppError ? err.message : 'Could not connect.') as Error & { data?: unknown };
        failure.data = { code: err instanceof AppError ? err.code : 'internal' };
        next(failure);
      },
    );
  });

  io.on('connection', (socket) => {
    const { userId } = socket.data;
    void socket.join(rooms.user(userId));
    if (audience === 'admin') {
      void socket.join(rooms.admins);
      return;
    }

    // The online dot: first device in → online; last device out → offline.
    if (deps.realtime.markOnline(userId)) void announcePresence(deps, userId, true);
    socket.on('disconnect', () => {
      if (deps.realtime.markOffline(userId)) void announcePresence(deps, userId, false);
    });

    // "typing…": relayed only to the other participants of a conversation the sender is in.
    const conversations = new Set<string>();
    socket.on('typing', (payload: unknown) => {
      const conversationId = (payload as { conversationId?: unknown } | null)?.conversationId;
      if (typeof conversationId !== 'string') return;
      relayTyping(deps, userId, conversationId, conversations).catch((err: unknown) => deps.logger.warn({ err }, 'typing not relayed'));
    });
  });

  return io;
}

async function authenticate(deps: Deps, audience: Audience, auth: Record<string, unknown>): Promise<SocketData> {
  const token = typeof auth['token'] === 'string' ? auth['token'] : '';
  if (!token) throw new AppError(401, 'unauthorized', 'Please log in.');

  const claims = verifyAccessToken(deps, token, audience);
  const user = await User.findById(claims.userId)
    .select({ roles: 1, status: 1, tokenVersion: 1, mustChangePassword: 1 })
    .lean();
  if (!user || user.status !== 'active' || user.tokenVersion !== claims.tokenVersion) {
    throw new AppError(401, 'unauthorized', 'Your session has ended. Please log in again.');
  }
  if (user.mustChangePassword) {
    throw new AppError(403, 'password_change_required', 'Please set a new password before continuing.');
  }
  if (audience === 'admin' && !user.roles.includes('admin')) {
    throw new AppError(403, 'forbidden', "You don't have access to this.");
  }
  return { userId: String(user._id), roles: user.roles };
}
