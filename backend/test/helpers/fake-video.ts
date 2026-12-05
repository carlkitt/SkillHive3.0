import { VideoService, type CallParticipant, type RoomSettings, type VideoRooms } from '../../src/modules/live/video.js';

/** Test-only LiveKit credentials: tokens are really signed with them, so tests can verify grants. */
export const VIDEO_TEST_CREDENTIALS = {
  url: 'wss://skillhive-test.livekit.cloud',
  apiKey: 'APIskillhivetest',
  apiSecret: 'skillhive-test-livekit-secret-0123456789',
} as const;

/** LiveKit's room API, in memory. */
export class FakeVideoRooms implements VideoRooms {
  readonly rooms = new Map<string, { settings: RoomSettings; participants: CallParticipant[] }>();
  readonly created: RoomSettings[] = [];
  readonly deleted: string[] = [];
  /** True: every call fails, as when LiveKit can't be reached. */
  down = false;

  createRoom(settings: RoomSettings): Promise<void> {
    this.check();
    this.created.push(settings);
    if (!this.rooms.has(settings.name)) this.rooms.set(settings.name, { settings, participants: [] });
    return Promise.resolve();
  }

  deleteRoom(name: string): Promise<void> {
    this.check();
    this.deleted.push(name);
    this.rooms.delete(name);
    return Promise.resolve();
  }

  listParticipants(name: string): Promise<CallParticipant[]> {
    this.check();
    return Promise.resolve(this.rooms.get(name)?.participants ?? []);
  }

  /** Someone connects to a room (what the app does with its token). */
  join(name: string, participant: CallParticipant): void {
    this.rooms.get(name)?.participants.push(participant);
  }

  private check(): void {
    if (this.down) throw new Error('LiveKit unreachable');
  }
}

export function fakeVideo(): { rooms: FakeVideoRooms; video: VideoService } {
  const rooms = new FakeVideoRooms();
  return { rooms, video: new VideoService(VIDEO_TEST_CREDENTIALS, rooms) };
}
