import { AccessToken, RoomConfiguration, RoomServiceClient, ServerError, TrackSource } from 'livekit-server-sdk';
import type { Config } from '../../config/env.js';
import type { Deps } from '../../deps.js';

/**
 * Video calls run on LiveKit Cloud: the media goes between the apps and LiveKit, never through
 * this server or Tailscale Funnel. The API only signs join tokens and manages rooms. Room calls
 * sit behind `VideoRooms` so tests can use a fake.
 */

export type CallRole = 'tutor' | 'learner';

export interface RoomSettings {
  name: string;
  /** Everyone in the call, the tutor included (VIDEO_CALL_MAX_PEOPLE). */
  maxParticipants: number;
  /** How long an empty room waits for its first person. */
  emptyTimeoutSeconds: number;
  /** How long a room stays open after the last person leaves (a dropped phone can come back). */
  departureTimeoutSeconds: number;
}

export interface CallParticipant {
  identity: string;
  name: string;
  joinedAt: Date | null;
}

export interface VideoRooms {
  /** Creates the room, or leaves an existing one as it is. */
  createRoom(settings: RoomSettings): Promise<void>;
  /** Ends the call for everyone in it. A room that's already gone is fine. */
  deleteRoom(name: string): Promise<void>;
  /** Who is in the call right now; [] when the room doesn't exist. */
  listParticipants(name: string): Promise<CallParticipant[]>;
}

/** What each side may send: tutors can share their screen; learners talk and show their camera. */
const PUBLISH_SOURCES: Record<CallRole, TrackSource[]> = {
  tutor: [TrackSource.CAMERA, TrackSource.MICROPHONE, TrackSource.SCREEN_SHARE, TrackSource.SCREEN_SHARE_AUDIO],
  learner: [TrackSource.CAMERA, TrackSource.MICROPHONE],
};

export interface JoinTokenInput {
  room: RoomSettings;
  /** The user's ID: LiveKit shows each identity once, so a second device replaces the first. */
  identity: string;
  name: string;
  role: CallRole;
  ttlSeconds: number;
}

export class VideoService {
  constructor(
    private readonly credentials: { url: string; apiKey: string; apiSecret: string },
    readonly rooms: VideoRooms,
  ) {}

  /** Where the app connects (wss://…). */
  get url(): string {
    return this.credentials.url;
  }

  /**
   * A token to join one room. Data messages (chat, raised hands) and attributes are allowed for
   * both roles. The room settings travel in the token too, so if LiveKit has closed an empty
   * room and someone rejoins, the new room keeps the same size limit.
   */
  joinToken(input: JoinTokenInput): Promise<string> {
    const token = new AccessToken(this.credentials.apiKey, this.credentials.apiSecret, {
      identity: input.identity,
      name: input.name,
      ttl: input.ttlSeconds,
      attributes: { role: input.role },
    });
    token.addGrant({
      roomJoin: true,
      room: input.room.name,
      canSubscribe: true,
      canPublish: true,
      canPublishSources: PUBLISH_SOURCES[input.role],
      canPublishData: true,
      canUpdateOwnMetadata: true,
    });
    token.roomConfig = new RoomConfiguration({
      maxParticipants: input.room.maxParticipants,
      emptyTimeout: input.room.emptyTimeoutSeconds,
      departureTimeout: input.room.departureTimeoutSeconds,
    });
    return token.toJwt();
  }
}

const isNotFound = (err: unknown) => err instanceof ServerError && (err.status === 404 || err.code === 'not_found');

/** LiveKit's room API over HTTPS (the same host as the app's wss:// address). */
class LiveKitRooms implements VideoRooms {
  private readonly client: RoomServiceClient;

  constructor(url: string, apiKey: string, apiSecret: string) {
    const host = url.replace(/^ws(s?):\/\//i, 'http$1://');
    this.client = new RoomServiceClient(host, apiKey, apiSecret, { requestTimeout: 10 });
  }

  async createRoom(s: RoomSettings): Promise<void> {
    await this.client.createRoom({
      name: s.name,
      maxParticipants: s.maxParticipants,
      emptyTimeout: s.emptyTimeoutSeconds,
      departureTimeout: s.departureTimeoutSeconds,
    });
  }

  async deleteRoom(name: string): Promise<void> {
    try {
      await this.client.deleteRoom(name);
    } catch (err) {
      if (!isNotFound(err)) throw err;
    }
  }

  async listParticipants(name: string): Promise<CallParticipant[]> {
    try {
      const people = await this.client.listParticipants(name);
      return people.map((p) => ({
        identity: p.identity,
        name: p.name,
        joinedAt: p.joinedAt ? new Date(Number(p.joinedAt) * 1000) : null,
      }));
    } catch (err) {
      if (isNotFound(err)) return [];
      throw err;
    }
  }
}

/** Null until LIVEKIT_URL, LIVEKIT_API_KEY and LIVEKIT_API_SECRET are set: online calls are off. */
export function createVideoService(config: Config): VideoService | null {
  const { url, apiKey, apiSecret } = config.livekit;
  if (!url || !apiKey || !apiSecret) return null;
  return new VideoService({ url, apiKey, apiSecret }, new LiveKitRooms(url, apiKey, apiSecret));
}

/**
 * Closes a slot's video room after it ended or was stopped, so nobody stays on the call.
 * Best effort: the session's outcome already stands, and LiveKit closes an empty room anyway.
 */
export async function closeVideoRoom(deps: Deps, roomName: string | null | undefined): Promise<void> {
  if (!roomName || !deps.video) return;
  try {
    await deps.video.rooms.deleteRoom(roomName);
  } catch (err) {
    deps.logger.warn({ err, roomName }, 'video room not closed');
  }
}
