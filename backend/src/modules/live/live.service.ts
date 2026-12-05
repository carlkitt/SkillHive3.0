import type { Types } from 'mongoose';
import { z } from 'zod';
import type { Deps } from '../../deps.js';
import { AppError, conflict, notFound } from '../../lib/errors.js';
import { Booking } from '../../models/booking.js';
import { Slot, type SlotDoc } from '../../models/slot.js';
import { TutoringSession } from '../../models/tutoring-session.js';
import { User } from '../../models/user.js';
import type { AuditEntry } from '../audit/audit.service.js';
import type { ClientMeta } from '../auth/refresh-tokens.js';
import { cancelSlotWithRefunds, completeSlot, formatWhen } from '../bookings/bookings.service.js';
import { TUTOR_PUBLIC_FIELDS, toSlotView, type SlotView } from '../catalog/presenter.js';
import { notify } from '../notifications/notifications.service.js';
import { toPublicUser, type PublicUser } from '../users/presenter.js';
import type { WalletState } from '../wallet/wallet.service.js';
import type { CallRole, RoomSettings, VideoService } from './video.js';

/**
 * Live sessions: the tutor goes live, learners with a booking join, the tutor ends it and is
 * paid (completeSlot). An online slot gets one LiveKit room; a face-to-face slot uses the same
 * Go live and End buttons with no room, so the Q2 and Q3 rules cover both.
 */

export const LIVE_RULES = {
  /** A tutor can go live this long before the start (and until the end). */
  earlyStartMinutes: 15,
  /** A join token is only for connecting; once in, LiveKit keeps the connection going itself. */
  tokenTtlSeconds: 15 * 60,
  /** An empty room waits this long for its first person… */
  emptyTimeoutSeconds: 15 * 60,
  /** …and stays this long after everyone left, so a dropped phone can come back. */
  departureTimeoutSeconds: 10 * 60,
} as const;

export const roomNameFor = (slotId: Types.ObjectId | string) => `slot-${String(slotId)}`;

const videoUnavailable = () =>
  new AppError(503, 'video_unavailable', 'Video calls aren’t available right now. Please try again in a moment.');

function requireVideo(deps: Deps): VideoService {
  if (!deps.video) throw videoUnavailable();
  return deps.video;
}

function roomSettings(deps: Deps, name: string): RoomSettings {
  return {
    name,
    maxParticipants: deps.config.business.videoCallMaxPeople,
    emptyTimeoutSeconds: LIVE_RULES.emptyTimeoutSeconds,
    departureTimeoutSeconds: LIVE_RULES.departureTimeoutSeconds,
  };
}

export interface CallAccess {
  /** The LiveKit address the app connects to (wss://…). */
  url: string;
  token: string;
  roomName: string;
  role: CallRole;
  /** Connect before this; ask for a new token after it. */
  expiresAt: string;
}

async function callAccess(deps: Deps, roomName: string, userId: string, role: CallRole): Promise<CallAccess> {
  const video = requireVideo(deps);
  const user = await User.findById(userId).select({ fullName: 1 }).lean();
  const token = await video.joinToken({
    room: roomSettings(deps, roomName),
    identity: userId,
    name: user?.fullName ?? 'SkillHive user',
    role,
    ttlSeconds: LIVE_RULES.tokenTtlSeconds,
  });
  return {
    url: video.url,
    token,
    roomName,
    role,
    expiresAt: new Date(deps.now().getTime() + LIVE_RULES.tokenTtlSeconds * 1000).toISOString(),
  };
}

export interface LiveStart {
  slot: SlotView;
  /** The tutor's way into the call (online slots); null for a face-to-face class. */
  call: CallAccess | null;
}

async function startResult(deps: Deps, slot: SlotDoc, tutorId: string): Promise<LiveStart> {
  return {
    slot: toSlotView(slot),
    call: slot.mode === 'online' && slot.roomName ? await callAccess(deps, slot.roomName, tutorId, 'tutor') : null,
  };
}

/**
 * Go live: from LIVE_RULES.earlyStartMinutes before the start until the end. An online slot's
 * room is made first, so a LiveKit outage leaves the slot scheduled (503) instead of live
 * without a call. Tapping twice is fine: the second tap gets the same call.
 */
export async function goLive(deps: Deps, tutorId: string, slotId: Types.ObjectId): Promise<LiveStart> {
  const now = deps.now();
  const slot = await Slot.findOne({ _id: slotId, tutor: tutorId }).lean();
  if (!slot) throw notFound('Slot not found.');
  if (slot.status === 'live') return startResult(deps, slot, tutorId);
  if (slot.status !== 'scheduled') throw conflict('slot_not_startable', `This slot is ${slot.status}.`);

  const opensAt = new Date(slot.startsAt.getTime() - LIVE_RULES.earlyStartMinutes * 60_000);
  if (now < opensAt) {
    throw conflict('too_early', `You can go live from ${formatWhen(opensAt, deps.config.timezone)}.`, { opensAt: opensAt.toISOString() });
  }
  if (now >= slot.endsAt) throw conflict('slot_over', 'This slot’s time is over, so it can’t start any more.');

  let roomName: string | undefined;
  if (slot.mode === 'online') {
    const video = requireVideo(deps);
    roomName = roomNameFor(slot._id);
    try {
      await video.rooms.createRoom(roomSettings(deps, roomName));
    } catch (err) {
      deps.logger.error({ err, slotId: String(slot._id) }, 'video room not created');
      throw videoUnavailable();
    }
  }

  const live = await Slot.findOneAndUpdate(
    { _id: slot._id, tutor: tutorId, status: 'scheduled', endsAt: { $gt: now } },
    { $set: { status: 'live', liveStartedAt: now, ...(roomName ? { roomName } : {}) } },
    { returnDocument: 'after' },
  ).lean();
  if (!live) {
    const current = await Slot.findById(slot._id).lean();
    if (current?.status === 'live') return startResult(deps, current, tutorId); // the other tap won
    throw conflict('slot_not_startable', `This slot is ${current?.status ?? 'gone'}.`);
  }
  await announceLive(deps, live);
  return startResult(deps, live, tutorId);
}

/** "Maria is live": to every booked learner (and the tutor's other devices, and the admin app). */
async function announceLive(deps: Deps, slot: SlotDoc): Promise<void> {
  const [booked, ts, tutor] = await Promise.all([
    Booking.find({ slot: slot._id, status: 'confirmed' }).select({ learner: 1 }).lean(),
    TutoringSession.findById(slot.session).select({ title: 1 }).lean(),
    User.findById(slot.tutor).select({ fullName: 1 }).lean(),
  ]);
  const slotId = String(slot._id);
  const payload = { slotId, mode: slot.mode, ...(slot.mode === 'face_to_face' && slot.venue ? { venue: slot.venue } : {}) };
  for (const { learner } of booked) deps.realtime.toUser(String(learner), 'slot:live', payload);
  deps.realtime.toUser(String(slot.tutor), 'slot:live', payload);
  deps.realtime.toAdmins('slot:live', payload);

  const title = ts?.title ?? 'Your session';
  await notify(
    deps,
    booked.map((b) => b.learner),
    {
      type: 'slot.live',
      title: `${tutor?.fullName ?? 'Your tutor'} is live`,
      body: slot.mode === 'online' ? `${title} has started. Join the call now.` : `${title} has started at ${slot.venue ?? 'the venue'}.`,
      data: { slotId },
    },
  );
}

/**
 * A token for the call: the tutor, or a learner with a booking, and only while the slot is live.
 * Anyone else gets 403 whatever the slot's state, so the answer doesn't depend on timing.
 */
export async function joinCall(deps: Deps, userId: string, slotId: Types.ObjectId): Promise<{ call: CallAccess }> {
  const slot = await Slot.findById(slotId).lean();
  if (!slot) throw notFound('Slot not found.');
  let role: CallRole | null = String(slot.tutor) === userId ? 'tutor' : null;
  // A completed booking only exists once the slot has ended; it gets "ended", not "not booked".
  if (!role && (await Booking.exists({ slot: slot._id, learner: userId, status: { $in: ['confirmed', 'completed'] } }))) role = 'learner';
  if (!role) throw new AppError(403, 'not_booked', 'Book this slot to join its call.');

  if (slot.status !== 'live') {
    const message = slot.status === 'scheduled' ? 'The call opens when the tutor goes live.' : `This session is ${slot.status}.`;
    throw conflict('slot_not_live', message, { status: slot.status });
  }
  if (slot.mode !== 'online' || !slot.roomName) {
    throw conflict('no_video_call', `This class meets face to face${slot.venue ? ` at ${slot.venue}` : ''}.`);
  }
  return { call: await callAccess(deps, slot.roomName, userId, role) };
}

/** The tutor's End button: completes the slot, pays the held bookings and closes the room. */
export async function endLive(
  deps: Deps,
  tutorId: string,
  slotId: Types.ObjectId,
): Promise<{ slot: SlotView; completed: number; earnedHoney: number; wallet?: WalletState }> {
  const result = await completeSlot(deps, { slotId, tutorId });
  return { slot: toSlotView(result.slot), completed: result.completed, earnedHoney: result.earnedHoney, wallet: result.wallet };
}

// ---------------------------------------------------------------------------------------------
// Admin: who is live now, and ending a session

export interface ParticipantView {
  identity: string;
  name: string;
  role: CallRole | 'unknown';
  joinedAt: string | null;
}

export interface LiveSessionView {
  slot: SlotView;
  session: { id: string; title: string };
  tutor: PublicUser | null;
  bookedCount: number;
  /** Who is on the call now (online slots); null for face to face, or when LiveKit couldn't be asked. */
  participants: ParticipantView[] | null;
  participantsError: boolean;
  /** Past its end time; the auto-close job completes it AUTO_COMPLETE_AFTER_HOURS after the end. */
  overtime: boolean;
}

export async function listLiveSessions(deps: Deps): Promise<{ sessions: LiveSessionView[]; videoAvailable: boolean }> {
  const now = deps.now();
  const slots = await Slot.find({ status: 'live' }).sort({ liveStartedAt: 1, _id: 1 }).limit(200).lean();
  const [sessions, tutors, bookings] = await Promise.all([
    TutoringSession.find({ _id: { $in: slots.map((s) => s.session) } }).select({ title: 1 }).lean(),
    User.find({ _id: { $in: slots.map((s) => s.tutor) } }).select(TUTOR_PUBLIC_FIELDS).lean(),
    Booking.find({ slot: { $in: slots.map((s) => s._id) }, status: 'confirmed' }).select({ slot: 1, learner: 1 }).lean(),
  ]);
  const titles = new Map(sessions.map((s) => [String(s._id), s.title]));
  const tutorById = new Map(tutors.map((u) => [String(u._id), u]));

  const views = await Promise.all(
    slots.map(async (slot): Promise<LiveSessionView> => {
      const learners = new Set(bookings.filter((b) => String(b.slot) === String(slot._id)).map((b) => String(b.learner)));
      let participants: ParticipantView[] | null = null;
      let participantsError = false;
      if (slot.mode === 'online' && slot.roomName) {
        try {
          participants = (await requireVideo(deps).rooms.listParticipants(slot.roomName)).map((p) => ({
            identity: p.identity,
            name: p.name,
            role: p.identity === String(slot.tutor) ? 'tutor' : learners.has(p.identity) ? 'learner' : 'unknown',
            joinedAt: p.joinedAt?.toISOString() ?? null,
          }));
        } catch (err) {
          if (!(err instanceof AppError)) deps.logger.warn({ err, slotId: String(slot._id) }, 'call participants not listed');
          participantsError = true;
        }
      }
      const tutor = tutorById.get(String(slot.tutor));
      return {
        slot: toSlotView(slot),
        session: { id: String(slot.session), title: titles.get(String(slot.session)) ?? 'Session' },
        tutor: tutor ? toPublicUser(tutor) : null,
        bookedCount: learners.size,
        participants,
        participantsError,
        overtime: now > slot.endsAt,
      };
    }),
  );
  return { sessions: views, videoAvailable: deps.video !== null };
}

export const forceEndSchema = z.object({
  /** complete: the session counts and the tutor is paid · refund: every learner gets their Honey back. */
  outcome: z.enum(['complete', 'refund']),
  reason: z.string().trim().min(5, 'Say why, in a few words.').max(300),
});

/**
 * An admin ends a live session (the admin app's Live rooms page): either as if the tutor had
 * ended it, or with full refunds (a no-show tutor, misconduct). Audited in the same transaction.
 */
export async function forceEndLive(
  deps: Deps,
  slotId: Types.ObjectId,
  input: z.infer<typeof forceEndSchema>,
  ctx: { adminId: string; meta: ClientMeta },
): Promise<{ slot: SlotView; outcome: 'complete' | 'refund'; completed: number; refunded: number; earnedHoney: number }> {
  const slot = await Slot.findById(slotId).lean();
  if (!slot) throw notFound('Slot not found.');
  if (slot.status !== 'live') throw conflict('slot_not_live', `This session is ${slot.status}, not live.`);

  const audit: AuditEntry = {
    actor: ctx.adminId,
    actorRoles: ['admin'],
    action: 'live.ended_by_admin',
    target: { kind: 'slot', id: slot._id },
    details: { outcome: input.outcome, reason: input.reason, tutorId: String(slot.tutor) },
    ...ctx.meta,
  };
  const ts = await TutoringSession.findById(slot.session).select({ title: 1 }).lean();
  const what = `${ts?.title ?? 'Your session'} (${formatWhen(slot.startsAt, deps.config.timezone)})`;
  const reason = input.reason.replace(/[.!?]+$/, '');

  if (input.outcome === 'complete') {
    const done = await completeSlot(deps, { slotId: slot._id, audit });
    await notify(deps, slot.tutor, {
      type: 'slot.ended_by_admin',
      title: 'SkillHive ended your session',
      body: `${what} was ended by SkillHive: ${reason}. It counts as completed${done.earnedHoney > 0 ? ` and ${done.earnedHoney} Honey is in your wallet` : ''}.`,
      data: { slotId: String(slot._id) },
    });
    return { slot: toSlotView(done.slot), outcome: 'complete', completed: done.completed, refunded: 0, earnedHoney: done.earnedHoney };
  }

  const stopped = await cancelSlotWithRefunds(deps, { slotId: slot._id, by: 'admin', reason: input.reason, audit });
  deps.realtime.toUser(String(slot.tutor), 'slot:cancelled', { slotId: String(slot._id), reason: input.reason });
  await notify(deps, slot.tutor, {
    type: 'slot.ended_by_admin',
    title: 'SkillHive stopped your session',
    body: `${what} was stopped by SkillHive: ${reason}. The learners got their Honey back, so it isn’t paid.`,
    data: { slotId: String(slot._id) },
  });
  return { slot: toSlotView(stopped.slot), outcome: 'refund', completed: 0, refunded: stopped.refunded, earnedHoney: 0 };
}
