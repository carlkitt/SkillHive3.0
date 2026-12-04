import type { DefaultEventsMap, Server } from 'socket.io';
import type { Role } from '../models/common.js';

export interface SocketData {
  userId: string;
  roles: Role[];
}

export type HiveServer = Server<DefaultEventsMap, DefaultEventsMap, DefaultEventsMap, SocketData>;

/** Room names (BUILD_PLAN §8): every device of a user, admins, a conversation, a live slot. */
export const rooms = {
  user: (userId: string) => `user:${userId}`,
  conversation: (id: string) => `conv:${id}`,
  slot: (id: string) => `slot:${id}`,
  admins: 'admins',
} as const;

/**
 * What services use to push events. The Socket.IO servers (public and admin listeners) are
 * attached at startup; before that, and in tests without sockets, emits go nowhere.
 */
export class Realtime {
  private readonly servers: HiveServer[] = [];
  /** Open app sockets per user (the "online dot"). One API process, so memory is enough. */
  private readonly online = new Map<string, number>();

  attach(io: HiveServer): void {
    this.servers.push(io);
  }

  /** Counts a new app socket; true if the user just came online. */
  markOnline(userId: string): boolean {
    const n = (this.online.get(userId) ?? 0) + 1;
    this.online.set(userId, n);
    return n === 1;
  }

  /** Counts a closed app socket; true if that was the user's last one. */
  markOffline(userId: string): boolean {
    const n = (this.online.get(userId) ?? 0) - 1;
    if (n > 0) {
      this.online.set(userId, n);
      return false;
    }
    this.online.delete(userId);
    return n === 0;
  }

  isOnline(userId: string): boolean {
    return this.online.has(userId);
  }

  toUser(userId: string, event: string, payload: unknown): void {
    for (const io of this.servers) io.to(rooms.user(userId)).emit(event, payload);
  }

  toAdmins(event: string, payload: unknown): void {
    for (const io of this.servers) io.to(rooms.admins).emit(event, payload);
  }

  /** Drops every open socket of a user (password change, deactivation); clients reconnect with a fresh token. */
  disconnectUser(userId: string): void {
    for (const io of this.servers) io.in(rooms.user(userId)).disconnectSockets(true);
  }

  async close(): Promise<void> {
    await Promise.all(this.servers.map((io) => io.close()));
    this.servers.length = 0;
    this.online.clear();
  }
}
