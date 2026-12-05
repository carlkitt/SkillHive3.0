/**
 * Checks the LiveKit settings in .env against LiveKit Cloud: creates a throwaway room with the
 * same limits a live slot gets, signs a join token for it, lists it, and deletes it.
 *
 *   npm run livekit:check
 *
 * Reads only the LIVEKIT_* settings (and VIDEO_CALL_MAX_PEOPLE), so it works before the rest of
 * .env is filled in. Prints no secrets. A room that can't be created means a wrong URL, key or secret.
 */
import { existsSync } from 'node:fs';
import { randomUUID } from 'node:crypto';
import { TokenVerifier } from 'livekit-server-sdk';
import { createVideoService } from '../modules/live/video.js';

async function main(): Promise<void> {
  if (existsSync('.env')) process.loadEnvFile('.env');
  const setting = (name: string) => process.env[name]?.trim() || undefined;
  const livekit = { url: setting('LIVEKIT_URL'), apiKey: setting('LIVEKIT_API_KEY'), apiSecret: setting('LIVEKIT_API_SECRET') };
  const video = createVideoService(livekit);
  if (!video) throw new Error('Set LIVEKIT_URL, LIVEKIT_API_KEY and LIVEKIT_API_SECRET in .env first.');
  if (!/^wss?:\/\/[^/\s]+/i.test(video.url)) {
    throw new Error('LIVEKIT_URL must be the wss:// address, e.g. wss://your-project.livekit.cloud');
  }

  const room = {
    name: `skillhive-check-${randomUUID().slice(0, 8)}`,
    maxParticipants: Number(setting('VIDEO_CALL_MAX_PEOPLE') ?? 10),
    emptyTimeoutSeconds: 60,
    departureTimeoutSeconds: 60,
  };
  console.log(`LiveKit at ${video.url}`);
  try {
    await video.rooms.createRoom(room);
  } catch (err) {
    const why = err instanceof Error ? err.message : String(err);
    throw new Error(`Couldn't create a room (${why}). Check LIVEKIT_URL, and that the key and secret are from the same project.`, {
      cause: err,
    });
  }
  console.log(`- created room ${room.name} (at most ${room.maxParticipants} people)`);
  try {
    const token = await video.joinToken({ room, identity: 'skillhive-check', name: 'SkillHive check', role: 'learner', ttlSeconds: 60 });
    const claims = await new TokenVerifier(livekit.apiKey!, livekit.apiSecret!).verify(token);
    console.log(`- signed a join token for ${claims.video?.room ?? '?'}`);
    console.log(`- people in the room: ${(await video.rooms.listParticipants(room.name)).length}`);
  } finally {
    await video.rooms.deleteRoom(room.name);
    console.log('- deleted the room');
  }
  console.log('LiveKit settings work.');
}

main().catch((err: unknown) => {
  console.error(err instanceof Error ? err.message : err);
  process.exit(1);
});
