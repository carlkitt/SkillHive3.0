/**
 * Checks the LiveKit settings in .env against LiveKit Cloud: creates a throwaway room with the
 * same limits a live slot gets, signs a join token for it, lists it, and deletes it.
 *
 *   npm run livekit:check
 *
 * Prints no secrets. A room that can't be created means a wrong URL, key or secret.
 */
import { existsSync } from 'node:fs';
import { randomUUID } from 'node:crypto';
import { TokenVerifier } from 'livekit-server-sdk';
import { loadConfig } from '../config/env.js';
import { createVideoService } from '../modules/live/video.js';

async function main(): Promise<void> {
  if (existsSync('.env')) process.loadEnvFile('.env');
  const config = loadConfig();
  const video = createVideoService(config);
  if (!video) throw new Error('Set LIVEKIT_URL, LIVEKIT_API_KEY and LIVEKIT_API_SECRET in .env first.');

  const room = {
    name: `skillhive-check-${randomUUID().slice(0, 8)}`,
    maxParticipants: config.business.videoCallMaxPeople,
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
    const claims = await new TokenVerifier(config.livekit.apiKey!, config.livekit.apiSecret!).verify(token);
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
