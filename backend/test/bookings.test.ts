import { Types } from 'mongoose';
import request from 'supertest';
import { afterAll, beforeAll, describe, expect, it, vi, type MockInstance } from 'vitest';
import { withTransaction } from '../src/db/connect.js';
import type { AppError } from '../src/lib/errors.js';
import { Booking } from '../src/models/booking.js';
import { HoneyTransaction } from '../src/models/honey-transaction.js';
import { InventoryItem } from '../src/models/inventory-item.js';
import { Notification } from '../src/models/notification.js';
import { Slot } from '../src/models/slot.js';
import { TutoringSession } from '../src/models/tutoring-session.js';
import { User } from '../src/models/user.js';
import { autoCloseSlots, bookSlot, completeSlot, sendReminders } from '../src/modules/bookings/bookings.service.js';
import { createSession } from '../src/modules/tutor/sessions.service.js';
import { auditLedger, credit, getWallet } from '../src/modules/wallet/wallet.service.js';
import { setupTestApp, type TestHarness } from './helpers/app.js';
import { bearer, createTestCategory, createTestTutor, createTestUser, loginAs, type ErrorBody } from './helpers/factories.js';

const HOUR = 3_600_000;

let t: TestHarness;
let events: MockInstance<(userId: string, event: string, payload: unknown) => void>;
let categoryId: Types.ObjectId;
const id: Record<string, string> = {};
const token: Record<string, string> = {};

beforeAll(async () => {
  t = await setupTestApp();
  events = vi.spyOn(t.deps.realtime, 'toUser');
  categoryId = (await createTestCategory({ name: 'Programming' }))._id;

  id['maria'] = (await createTestTutor(t.deps, { username: 'b.maria', fullName: 'Maria Santos', extra: { level: 3 } })).id;
  id['jorge'] = (await createTestTutor(t.deps, { username: 'b.jorge', fullName: 'Jorge Mirano' })).id;
  for (const name of ['ana', 'ben', 'cara', 'dana', 'fay', 'gus']) {
    id[name] = (await createTestUser(t.deps, { username: `b.${name}` })).id;
  }
  for (const name of ['maria', 'jorge', 'ana', 'ben', 'cara', 'dana', 'fay', 'gus']) {
    token[name] = (await loginAs(t.app, `b.${name}`)).accessToken;
  }
  id['java'] = await addSession(id['maria'], 'Java Fundamentals', 100);
  id['sql'] = await addSession(id['jorge'], 'SQL Joins', 60);
});

afterAll(async () => {
  events.mockRestore();
  await t.close();
});

// ---------------------------------------------------------------------------------------------
// Helpers

const as = (who: string) => {
  const auth = bearer(token[who]!);
  return {
    get: (path: string) => request(t.app).get(`/api/v1${path}`).set('Authorization', auth),
    post: (path: string, body: object = {}) => request(t.app).post(`/api/v1${path}`).set('Authorization', auth).send(body),
    patch: (path: string, body: object = {}) => request(t.app).patch(`/api/v1${path}`).set('Authorization', auth).send(body),
    delete: (path: string) => request(t.app).delete(`/api/v1${path}`).set('Authorization', auth),
  };
};
const errorCode = (res: request.Response) => (res.body as ErrorBody).error?.code;
const oid = (value: string) => new Types.ObjectId(value);
/** The error a service call failed with (null if it didn't fail). */
const failure = (p: Promise<unknown>) => p.then(() => null, (e: unknown) => e as AppError);
const at = (hours: number) => new Date(t.clock.now().getTime() + hours * HOUR);

async function addSession(tutorId: string, title: string, priceHoney: number) {
  return (await createSession(t.deps, tutorId, { categoryId, title, skills: [], priceHoney, description: `${title}.` })).id;
}

/** A slot straight into the database (the tutor rules are tested in tutor.test.ts). */
async function addSlot(
  tutor: string,
  session: string,
  opts: { inHours?: number; capacity?: number; booked?: number; status?: 'scheduled' | 'live' | 'cancelled' } = {},
) {
  const startsAt = at(opts.inHours ?? 48);
  const [slot] = await Slot.create([
    {
      session,
      tutor,
      startsAt,
      endsAt: new Date(startsAt.getTime() + HOUR),
      capacity: opts.capacity ?? 5,
      bookedCount: opts.booked ?? 0,
      status: opts.status ?? 'scheduled',
    },
  ]);
  return String(slot!._id);
}

let keyCounter = 0;
function give(userId: string, honey: number) {
  keyCounter += 1;
  return withTransaction((session) => credit(session, { userId, type: 'topup', key: `test:b:${keyCounter}` }, honey));
}

async function addVoucher(owner: string, name: string, terms: { percentOff?: number; honeyOff?: number; code?: string }) {
  const [item] = await InventoryItem.create([{ owner, kind: 'voucher', name, voucher: terms }]);
  return String(item!._id);
}

const seatsTaken = async (slotId: string) => (await Slot.findById(slotId).lean())!.bookedCount;
const balanceOf = async (userId: string) => (await getWallet(userId)).balance;
const voucherStatus = async (itemId: string) => (await InventoryItem.findById(itemId).lean())!.status;
const sent = (event: string) => events.mock.calls.filter(([, name]) => name === event).map(([userId, , payload]) => ({ userId, payload }));

interface BookingBody {
  booking: { id: string; status: string; paidHoney: number; cancel: { allowed: boolean } };
  wallet: { balance: number };
}
interface CartBody {
  cart: { items: { id: string; problem: { code: string } | null; paidHoney: number }[]; payableTotalHoney: number; balance: number };
}

// ---------------------------------------------------------------------------------------------

describe('booking a seat', () => {
  it('quotes the price, the voucher and the balance after, without taking anything', async () => {
    await give(id['ana']!, 250);
    const slotId = await addSlot(id['maria']!, id['java']!);
    const voucher = await addVoucher(id['ana']!, 'Study Buddy 30%', { percentOff: 30, code: 'SB30' });

    const res = await as('ana').get(`/bookings/quote?slotId=${slotId}&voucherItemId=${voucher}`);
    expect(res.status).toBe(200);
    expect(res.body).toMatchObject({
      slot: { id: slotId, seatsLeft: 5 },
      session: { id: id['java'], title: 'Java Fundamentals' },
      priceHoney: 100,
      voucher: { id: voucher, name: 'Study Buddy 30%', code: 'SB30', percentOff: 30 },
      discountHoney: 30,
      paidHoney: 70,
      balance: 250,
      balanceAfter: 180,
      shortBy: 0,
      canBook: true,
      problem: null,
      vouchers: [{ id: voucher, discountHoney: 30 }],
    });
    expect(await seatsTaken(slotId)).toBe(0);
    expect(await voucherStatus(voucher)).toBe('owned');
  });

  it('books: takes the seat and the Honey, holds it, and tells the tutor', async () => {
    const slotId = await addSlot(id['maria']!, id['java']!, { capacity: 2 });
    events.mockClear();

    const res = await as('ana').post('/bookings', { slotId, expectedPaidHoney: 100 });
    expect(res.status, JSON.stringify(res.body)).toBe(201);
    expect(res.body).toMatchObject({
      booking: {
        status: 'confirmed',
        escrow: 'held',
        priceHoney: 100,
        discountHoney: 0,
        paidHoney: 100,
        slot: { id: slotId, seatsLeft: 1 },
        session: { id: id['java'], title: 'Java Fundamentals' },
        tutor: { id: id['maria'], fullName: 'Maria Santos' },
        cancel: { allowed: true },
      },
      wallet: { balance: 150 },
    });
    const bookingId = (res.body as BookingBody).booking.id;
    expect(await seatsTaken(slotId)).toBe(1);

    const line = await HoneyTransaction.findOne({ user: id['ana'], type: 'booking_payment' }).lean();
    expect(line).toMatchObject({ amount: -100, balanceAfter: 150, ref: { kind: 'booking' } });
    expect(line!.note).toMatch(/^Java Fundamentals, /);

    expect(sent('booking:new')).toEqual([{ userId: id['maria'], payload: { bookingId, slotId } }]);
    expect(sent('wallet:updated')).toEqual([{ userId: id['ana'], payload: { wallet: { balance: 150, cashable: 0, cashoutHeld: 0 } } }]);

    // One seat each.
    expect(errorCode(await as('ana').post('/bookings', { slotId }))).toBe('already_booked');
    expect(await balanceOf(id['ana']!)).toBe(150);

    const mine = await as('ana').get('/bookings');
    expect((mine.body as { items: { id: string }[] }).items.map((b) => b.id)).toContain(bookingId);
    // What the Bookings page shows of the session: what it's about, its hive and its cover.
    expect((await as('ana').get(`/bookings/${bookingId}`)).body).toMatchObject({
      booking: {
        id: bookingId,
        session: {
          id: id['java'],
          title: 'Java Fundamentals',
          description: 'Java Fundamentals.',
          skills: [],
          category: { id: String(categoryId), name: 'Programming' },
          picture: null,
        },
      },
    });
    // Nobody else sees it, or can cancel it.
    expect((await as('ben').get(`/bookings/${bookingId}`)).status).toBe(404);
    expect((await as('ben').post(`/bookings/${bookingId}/cancel`)).status).toBe(404);
  });

  it('refuses without changing anything', async () => {
    const slotId = await addSlot(id['maria']!, id['java']!);
    await give(id['ben']!, 50);

    const poor = await as('ben').post('/bookings', { slotId });
    expect(poor.status).toBe(402);
    expect(poor.body).toMatchObject({ error: { code: 'not_enough_honey', details: { need: 50, balance: 50 } } });
    const quote = await as('ben').get(`/bookings/quote?slotId=${slotId}`);
    expect(quote.body).toMatchObject({ canBook: false, shortBy: 50, problem: null });

    expect(errorCode(await as('maria').post('/bookings', { slotId }))).toBe('own_slot');
    const changed = await as('ana').post('/bookings', { slotId, expectedPaidHoney: 90 });
    expect(changed.body).toMatchObject({ error: { code: 'price_changed', details: { paidHoney: 100 } } });

    const started = await addSlot(id['maria']!, id['java']!, { inHours: -0.5 });
    expect(errorCode(await as('ana').post('/bookings', { slotId: started }))).toBe('slot_started');
    const cancelled = await addSlot(id['maria']!, id['java']!, { status: 'cancelled' });
    expect(errorCode(await as('ana').post('/bookings', { slotId: cancelled }))).toBe('slot_unavailable');
    const full = await addSlot(id['maria']!, id['java']!, { capacity: 1, booked: 1 });
    expect(errorCode(await as('ana').post('/bookings', { slotId: full }))).toBe('slot_full');
    const retired = await addSession(id['maria']!, 'Retired Course', 10);
    const retiredSlot = await addSlot(id['maria']!, retired);
    await TutoringSession.updateOne({ _id: retired }, { $set: { active: false } });
    expect(errorCode(await as('ana').post('/bookings', { slotId: retiredSlot }))).toBe('slot_unavailable');
    expect((await as('ana').post('/bookings', { slotId: String(new Types.ObjectId()) })).status).toBe(404);

    for (const s of [slotId, started, cancelled, retiredSlot]) expect(await seatsTaken(s)).toBe(0);
    expect(await seatsTaken(full)).toBe(1);
    expect(await Booking.countDocuments({ learner: { $in: [id['ben']!, id['maria']!] } })).toBe(0);
    expect(await balanceOf(id['ben']!)).toBe(50);
    expect(await balanceOf(id['ana']!)).toBe(150);
  });

  it('ten learners racing for three seats: exactly three get in', async () => {
    const slotId = await addSlot(id['maria']!, id['java']!, { capacity: 3 });
    const racers = await Promise.all(Array.from({ length: 10 }, (_, i) => createTestUser(t.deps, { username: `b.racer${i}` })));
    for (const r of racers) await give(r.id, 200);

    const results = await Promise.allSettled(racers.map((r) => bookSlot(t.deps, r.id, { slotId: oid(slotId) })));
    const lost = results.flatMap((r) => (r.status === 'rejected' ? [(r.reason as AppError).code] : []));
    expect(results.filter((r) => r.status === 'fulfilled')).toHaveLength(3);
    expect(lost).toEqual(Array<string>(7).fill('slot_full'));

    expect(await seatsTaken(slotId)).toBe(3);
    expect(await Booking.countDocuments({ slot: slotId, status: 'confirmed' })).toBe(3);
    const balances = await Promise.all(racers.map((r) => balanceOf(r.id)));
    expect(balances.filter((b) => b === 100)).toHaveLength(3);
    expect(balances.filter((b) => b === 200)).toHaveLength(7);
  });

  it('a voucher pays for one booking only, even when used twice at once', async () => {
    await give(id['ben']!, 450); // 500
    const [a, b, c, d] = [
      await addSlot(id['maria']!, id['java']!),
      await addSlot(id['maria']!, id['java']!),
      await addSlot(id['maria']!, id['java']!),
      await addSlot(id['maria']!, id['java']!),
    ];
    const forty = await addVoucher(id['ben']!, '40 Honey off', { honeyOff: 40 });

    const first = await as('ben').post('/bookings', { slotId: a, voucherItemId: forty, expectedPaidHoney: 60 });
    expect(first.body).toMatchObject({
      booking: { priceHoney: 100, discountHoney: 40, paidHoney: 60, voucher: { name: '40 Honey off' } },
      wallet: { balance: 440 },
    });
    expect(await InventoryItem.findById(forty).lean()).toMatchObject({ status: 'used', usedOn: { kind: 'booking' } });
    expect(errorCode(await as('ben').get(`/bookings/quote?slotId=${b}&voucherItemId=${forty}`))).toBe('voucher_used');
    expect(errorCode(await as('ben').post('/bookings', { slotId: b, voucherItemId: forty }))).toBe('voucher_used');
    expect(await seatsTaken(b)).toBe(0);
    expect(await balanceOf(id['ben']!)).toBe(440);

    // The same voucher on two phones at the same moment.
    const half = await addVoucher(id['ben']!, 'Half off', { percentOff: 50 });
    const both = await Promise.allSettled([b, c].map((slotId) => bookSlot(t.deps, id['ben']!, { slotId: oid(slotId), voucherItemId: oid(half) })));
    expect(both.filter((r) => r.status === 'fulfilled')).toHaveLength(1);
    expect(both.flatMap((r) => (r.status === 'rejected' ? [(r.reason as AppError).code] : []))).toEqual(['voucher_used']);
    expect((await seatsTaken(b)) + (await seatsTaken(c))).toBe(1);
    expect(await balanceOf(id['ben']!)).toBe(390);

    // Someone else's voucher doesn't exist for you.
    const anas = await addVoucher(id['ana']!, 'Ana’s voucher', { honeyOff: 10 });
    expect((await as('ben').post('/bookings', { slotId: d, voucherItemId: anas })).status).toBe(404);
    expect(await voucherStatus(anas)).toBe('owned');
    expect(await seatsTaken(d)).toBe(0);
  });
});

describe('refunds', () => {
  it('the learner cancels a day ahead: Honey, voucher and seat all come back', async () => {
    await give(id['cara']!, 200);
    const slotId = await addSlot(id['maria']!, id['java']!, { inHours: 30 });
    const quarter = await addVoucher(id['cara']!, '25% off', { percentOff: 25 });

    const booked = await as('cara').post('/bookings', { slotId, voucherItemId: quarter });
    expect(booked.body).toMatchObject({ booking: { paidHoney: 75 }, wallet: { balance: 125 } });
    const bookingId = (booked.body as BookingBody).booking.id;

    const res = await as('cara').post(`/bookings/${bookingId}/cancel`);
    expect(res.status).toBe(200);
    expect(res.body).toMatchObject({ booking: { status: 'cancelled', escrow: 'refunded', cancelledBy: 'learner', cancel: { allowed: false } } });
    expect(await balanceOf(id['cara']!)).toBe(200);
    expect(await seatsTaken(slotId)).toBe(0);
    const voucher = await InventoryItem.findById(quarter).lean();
    expect(voucher).toMatchObject({ status: 'owned' });
    expect(voucher).not.toHaveProperty('usedOn');
    expect(await HoneyTransaction.findOne({ user: id['cara'], type: 'booking_refund' }).lean()).toMatchObject({
      amount: 75,
      note: 'Refund: you cancelled',
    });

    expect(errorCode(await as('cara').post(`/bookings/${bookingId}/cancel`))).toBe('booking_closed');
    expect(await balanceOf(id['cara']!)).toBe(200);
    // The voucher and the seat can be used again.
    expect((await as('cara').post('/bookings', { slotId, voucherItemId: quarter })).status).toBe(201);
  });

  it('within 24 hours of the start, the learner can’t cancel', async () => {
    const slotId = await addSlot(id['maria']!, id['java']!, { inHours: 10 });
    const booked = await as('cara').post('/bookings', { slotId });
    expect(booked.body).toMatchObject({ booking: { cancel: { allowed: false } }, wallet: { balance: 25 } });

    const res = await as('cara').post(`/bookings/${(booked.body as BookingBody).booking.id}/cancel`);
    expect(res.status).toBe(409);
    expect(res.body).toMatchObject({ error: { code: 'too_late_to_cancel', details: { deadline: expect.any(String) as string } } });
    expect(await balanceOf(id['cara']!)).toBe(25);
    expect(await seatsTaken(slotId)).toBe(1);
  });

  it('the tutor can turn one learner away before the start: full refund', async () => {
    await give(id['dana']!, 300);
    const slotId = await addSlot(id['maria']!, id['java']!, { capacity: 3 });
    const danas = ((await as('dana').post('/bookings', { slotId })).body as BookingBody).booking.id;
    await as('ana').post('/bookings', { slotId });

    const list = await as('maria').get(`/tutor/slots/${slotId}/bookings`);
    expect(list.status).toBe(200);
    const rows = (list.body as { bookings: Record<string, unknown>[] }).bookings;
    expect(rows).toHaveLength(2);
    expect(rows[0]).toMatchObject({ status: 'confirmed', priceHoney: 100, learner: { username: expect.any(String) as string } });
    expect(rows[0]).not.toHaveProperty('paidHoney');
    expect((await as('jorge').get(`/tutor/slots/${slotId}/bookings`)).status).toBe(404);
    expect((await as('ana').get(`/tutor/slots/${slotId}/bookings`)).status).toBe(403);

    expect((await as('maria').post(`/tutor/bookings/${danas}/decline`, {})).status).toBe(400);
    expect((await as('jorge').post(`/tutor/bookings/${danas}/decline`, { reason: 'Not mine' })).status).toBe(404);
    events.mockClear();
    const res = await as('maria').post(`/tutor/bookings/${danas}/decline`, { reason: 'This topic is too advanced for now' });
    expect(res.body).toMatchObject({ booking: { status: 'declined', cancelledBy: 'tutor', cancelReason: 'This topic is too advanced for now' } });
    expect(await balanceOf(id['dana']!)).toBe(300);
    expect(await seatsTaken(slotId)).toBe(1);
    expect(sent('booking:updated').map((e) => e.userId)).toEqual([id['dana'], id['maria']]);
    expect(sent('wallet:updated').map((e) => e.userId)).toEqual([id['dana']]);

    expect(errorCode(await as('maria').post(`/tutor/bookings/${danas}/decline`, { reason: 'Again' }))).toBe('booking_closed');
    const past = await as('dana').get('/bookings?when=past');
    expect((past.body as { items: { id: string; status: string }[] }).items).toEqual([
      expect.objectContaining({ id: danas, status: 'declined' }),
    ]);
  });

  it('cancelling a booked slot refunds everyone, vouchers too', async () => {
    await give(id['ana']!, 500);
    const slotId = await addSlot(id['maria']!, id['java']!, { capacity: 4 });
    const twenty = await addVoucher(id['ben']!, '20 Honey off', { honeyOff: 20 });
    const [benBefore, anaBefore] = [await balanceOf(id['ben']!), await balanceOf(id['ana']!)];
    await as('ben').post('/bookings', { slotId, voucherItemId: twenty });
    await as('ana').post('/bookings', { slotId });
    expect(await balanceOf(id['ben']!)).toBe(benBefore - 80);

    expect((await as('jorge').post(`/tutor/slots/${slotId}/cancel`)).status).toBe(404);
    events.mockClear();
    const res = await as('maria').post(`/tutor/slots/${slotId}/cancel`, { reason: 'I’m sick today' });
    expect(res.status).toBe(200);
    expect(res.body).toMatchObject({ slot: { id: slotId, status: 'cancelled' }, refunded: 2 });

    expect(await balanceOf(id['ben']!)).toBe(benBefore);
    expect(await balanceOf(id['ana']!)).toBe(anaBefore);
    expect(await voucherStatus(twenty)).toBe('owned');
    const bookings = await Booking.find({ slot: slotId }).lean();
    expect(bookings.map((b) => [b.status, b.escrow, b.cancelledBy, b.cancelReason])).toEqual([
      ['cancelled', 'refunded', 'tutor', 'I’m sick today'],
      ['cancelled', 'refunded', 'tutor', 'I’m sick today'],
    ]);
    expect(sent('slot:cancelled').map((e) => e.userId).sort()).toEqual([id['ana'], id['ben']].sort());
    expect(errorCode(await as('maria').post(`/tutor/slots/${slotId}/cancel`))).toBe('slot_not_cancellable');
  });
});

describe('completion', () => {
  it('ending a live session pays the tutor the full price, voucher or not', async () => {
    const lena = await createTestTutor(t.deps, { username: 'b.lena' });
    token['lena'] = (await loginAs(t.app, 'b.lena')).accessToken;
    const course = await addSession(lena.id, 'Data Structures', 60);
    const slotId = await addSlot(lena.id, course, { inHours: 1, capacity: 2 });

    // Dana pays in full; Fay's voucher covers the whole price.
    await give(id['fay']!, 100);
    const free = await addVoucher(id['fay']!, 'Free session', { honeyOff: 60 });
    await as('dana').post('/bookings', { slotId });
    const fays = await as('fay').post('/bookings', { slotId, voucherItemId: free });
    expect(fays.body).toMatchObject({ booking: { paidHoney: 0, discountHoney: 60 }, wallet: { balance: 100 } });
    expect(await HoneyTransaction.countDocuments({ user: id['fay'], type: 'booking_payment' })).toBe(0);

    expect((await as('lena').get('/tutor/summary')).body).toMatchObject({ incomingHoney: 120, wallet: { balance: 0 } });

    expect(await failure(completeSlot(t.deps, { slotId: oid(slotId), tutorId: lena.id }))).toMatchObject({ code: 'slot_not_live' });
    await Slot.updateOne({ _id: slotId }, { $set: { status: 'live', liveStartedAt: t.clock.now() } });
    expect(await failure(completeSlot(t.deps, { slotId: oid(slotId), tutorId: id['maria']! }))).toMatchObject({ status: 404 });

    const done = await completeSlot(t.deps, { slotId: oid(slotId), tutorId: lena.id });
    expect(done).toMatchObject({ completed: 2, earnedHoney: 120, wallet: { balance: 120, cashable: 120 } });
    expect(await Booking.find({ slot: slotId }).lean()).toEqual([
      expect.objectContaining({ status: 'completed', escrow: 'released' }),
      expect.objectContaining({ status: 'completed', escrow: 'released' }),
    ]);
    const earnings = await HoneyTransaction.find({ user: lena.id, type: 'earning' }).lean();
    expect(earnings.map((e) => [e.amount, e.cashableDelta])).toEqual([
      [60, 60],
      [60, 60],
    ]);
    expect((await User.findById(lena.id).lean())?.tutorProfile?.sessionsDone).toBe(1);
    expect((await TutoringSession.findById(course).lean())?.completedCount).toBe(1);
    expect((await as('lena').get('/tutor/summary')).body).toMatchObject({ incomingHoney: 0, wallet: { balance: 120, cashable: 120 } });

    expect(await failure(completeSlot(t.deps, { slotId: oid(slotId) }))).toMatchObject({ code: 'slot_not_live' });
    const danas = await Booking.findOne({ slot: slotId, learner: id['dana'] }).lean();
    expect(errorCode(await as('dana').post(`/bookings/${String(danas!._id)}/cancel`))).toBe('booking_closed');
    expect(await voucherStatus(free)).toBe('used');
  });

  it('reminds the tutor and every booked learner 15 minutes before, once', async () => {
    const soon = await addSlot(id['jorge']!, id['sql']!, { inHours: 10 / 60 });
    const later = await addSlot(id['jorge']!, id['sql']!, { inHours: 0.5 });
    await addSlot(id['jorge']!, id['sql']!, { inHours: 12 / 60 }); // nobody booked
    await bookSlot(t.deps, id['ana']!, { slotId: oid(soon) });
    await bookSlot(t.deps, id['ana']!, { slotId: oid(later) });

    events.mockClear();
    expect(await sendReminders(t.deps)).toBe(1);
    expect(sent('slot:reminder')).toEqual([
      { userId: id['jorge'], payload: expect.objectContaining({ slotId: soon, sessionTitle: 'SQL Joins' }) as object },
      { userId: id['ana'], payload: expect.objectContaining({ slotId: soon }) as object },
    ]);
    // It also lands in both bells, so a phone that was asleep still has it.
    const reminders = await Notification.find({ type: 'slot.reminder', 'data.slotId': soon }).lean();
    expect(reminders.map((n) => String(n.user)).sort()).toEqual([id['ana'], id['jorge']].sort());
    expect(reminders[0]).toMatchObject({ title: 'Starting in 15 minutes' });
    expect(reminders[0]!.body).toMatch(/^SQL Joins starts /);
    expect(await sendReminders(t.deps)).toBe(0);
  });
});

describe('a room change', () => {
  it('tells every booked learner where the class meets now', async () => {
    const startsAt = at(72);
    const [slot] = await Slot.create([
      {
        session: id['java'],
        tutor: id['maria'],
        startsAt,
        endsAt: new Date(startsAt.getTime() + HOUR),
        capacity: 3,
        mode: 'face_to_face',
        venue: 'Room 301, CCS Building',
      },
    ]);
    const slotId = String(slot!._id);
    const hal = (await createTestUser(t.deps, { username: 'b.hal' })).id;
    id['hal'] = hal;
    token['hal'] = (await loginAs(t.app, 'b.hal')).accessToken;
    await give(hal, 100);
    const { booking } = await bookSlot(t.deps, hal, { slotId: oid(slotId) });
    events.mockClear();

    // Same room again, or only the topic: nobody is bothered.
    expect((await as('maria').patch(`/tutor/slots/${slotId}`, { venue: 'Room 301, CCS Building', topic: 'Loops' })).status).toBe(200);
    expect(await Notification.countDocuments({ type: 'slot.venue_changed' })).toBe(0);

    const res = await as('maria').patch(`/tutor/slots/${slotId}`, { venue: 'Room 405, CCS Building' });
    expect(res.status, JSON.stringify(res.body)).toBe(200);
    expect(sent('slot:updated')).toEqual([{ userId: id['hal'], payload: { slotId, venue: 'Room 405, CCS Building' } }]);
    const notes = await Notification.find({ type: 'slot.venue_changed' }).lean();
    expect(notes.map((n) => String(n.user))).toEqual([id['hal']]);
    expect(notes[0]!.body).toMatch(/^Java Fundamentals \(.+\) now meets at Room 405, CCS Building\.$/);

    // A learner who cancelled isn't told about later changes.
    expect((await as('hal').post(`/bookings/${booking.id}/cancel`)).status).toBe(200);
    await as('maria').patch(`/tutor/slots/${slotId}`, { venue: 'Room 210, CCS Building' });
    expect(await Notification.countDocuments({ type: 'slot.venue_changed' })).toBe(1);
  });
});

describe('HiveCart', () => {
  it('lives on the server, flags what can’t be booked, and pays for the rest', async () => {
    await give(id['fay']!, 200); // 300
    const half = await addVoucher(id['fay']!, 'Half off', { percentOff: 50 });
    const java = await addSlot(id['maria']!, id['java']!);
    const sql = await addSlot(id['jorge']!, id['sql']!, { capacity: 1 });
    const full = await addSlot(id['maria']!, id['java']!, { capacity: 1, booked: 1 });

    const added = await as('fay').post('/cart/items', { slotId: java, voucherItemId: half });
    expect(added.status).toBe(201);
    expect(added.body).toMatchObject({
      cart: {
        items: [
          {
            slot: { id: java },
            session: { title: 'Java Fundamentals' },
            tutor: { id: id['maria'] },
            voucher: { id: half, discountHoney: 50 },
            priceHoney: 100,
            discountHoney: 50,
            paidHoney: 50,
            problem: null,
          },
        ],
      },
    });
    const cart = (await as('fay').post('/cart/items', { slotId: sql })).body as CartBody;
    expect(cart.cart).toMatchObject({ payableTotalHoney: 110, balance: 300, shortBy: 0 });
    const [javaItem, sqlItem] = cart.cart.items.map((i) => i.id);

    expect(errorCode(await as('fay').post('/cart/items', { slotId: java }))).toBe('already_in_cart');
    expect(errorCode(await as('fay').post('/cart/items', { slotId: full }))).toBe('slot_full');
    expect(errorCode(await as('maria').post('/cart/items', { slotId: java }))).toBe('own_slot');
    expect((await as('fay').post('/cart/items', { slotId: String(new Types.ObjectId()) })).status).toBe(404);
    // The same cart from another device.
    expect(((await as('fay').get('/cart')).body as CartBody).cart.items).toHaveLength(2);

    // Someone takes the last SQL seat while it sits in the cart.
    await bookSlot(t.deps, id['dana']!, { slotId: oid(sql) });
    const flagged = (await as('fay').get('/cart')).body as CartBody;
    expect(flagged.cart.items[1]!.problem).toMatchObject({ code: 'slot_full' });
    expect(flagged.cart.payableTotalHoney).toBe(50);

    const blocked = await as('fay').post('/cart/checkout');
    expect(blocked.status).toBe(409);
    expect(blocked.body).toMatchObject({ error: { code: 'checkout_blocked', details: { items: [{ itemId: sqlItem, code: 'slot_full' }] } } });
    expect(await balanceOf(id['fay']!)).toBe(300);
    expect(await voucherStatus(half)).toBe('owned');
    expect(await seatsTaken(java)).toBe(0);

    const paid = await as('fay').post('/cart/checkout', { itemIds: [javaItem], expectedTotalHoney: 50 });
    expect(paid.status, JSON.stringify(paid.body)).toBe(200);
    expect(paid.body).toMatchObject({
      bookings: [{ slot: { id: java }, priceHoney: 100, discountHoney: 50, paidHoney: 50, status: 'confirmed' }],
      wallet: { balance: 250 },
      cart: { items: [{ id: sqlItem }] },
    });
    expect(await voucherStatus(half)).toBe('used');
    expect(await seatsTaken(java)).toBe(1);

    expect((await as('fay').delete(`/cart/items/${sqlItem}`)).body).toMatchObject({ cart: { items: [], payableTotalHoney: 0 } });
    expect(errorCode(await as('fay').post('/cart/checkout'))).toBe('cart_empty');
  });

  it('checks out all or nothing', async () => {
    await give(id['gus']!, 150);
    const java = await addSlot(id['maria']!, id['java']!);
    const sql = await addSlot(id['jorge']!, id['sql']!);
    await as('gus').post('/cart/items', { slotId: java });
    const items = ((await as('gus').post('/cart/items', { slotId: sql })).body as CartBody).cart.items.map((i) => i.id);
    const [javaItem, sqlItem] = items;

    const poor = await as('gus').post('/cart/checkout');
    expect(poor.status).toBe(402);
    expect(poor.body).toMatchObject({ error: { code: 'not_enough_honey', details: { need: 10, balance: 150 } } });
    await give(id['gus']!, 50); // 200
    expect((await as('gus').post('/cart/checkout', { expectedTotalHoney: 150 })).body).toMatchObject({
      error: { code: 'price_changed', details: { totalHoney: 160 } },
    });

    // One voucher can't go on two items.
    const ten = await addVoucher(id['gus']!, '10 Honey off', { honeyOff: 10 });
    await as('gus').patch(`/cart/items/${javaItem}`, { voucherItemId: ten });
    const twice = (await as('gus').patch(`/cart/items/${sqlItem}`, { voucherItemId: ten })).body as CartBody;
    expect(twice.cart.items.map((i) => i.problem?.code ?? null)).toEqual([null, 'voucher_repeated']);
    expect(errorCode(await as('gus').post('/cart/checkout'))).toBe('checkout_blocked');
    await as('gus').patch(`/cart/items/${javaItem}`, { voucherItemId: null });
    expect(((await as('gus').get('/cart')).body as CartBody).cart).toMatchObject({ payableTotalHoney: 150 });

    // The voucher on the second item gets spent on another device mid-checkout: the first item,
    // already booked inside the transaction, is undone too.
    const realUpdate = InventoryItem.findOneAndUpdate.bind(InventoryItem);
    const spy = vi.spyOn(InventoryItem, 'findOneAndUpdate').mockImplementationOnce(((filter: object, update: object, options: object) => ({
      lean: async () => {
        await InventoryItem.updateOne({ _id: ten }, { $set: { status: 'used', usedOn: { kind: 'booking', id: new Types.ObjectId() } } });
        return realUpdate(filter, update, options).lean();
      },
    })) as never);
    const failed = await as('gus').post('/cart/checkout', { expectedTotalHoney: 150 });
    spy.mockRestore();
    expect(failed.status).toBe(409);
    expect(failed.body).toMatchObject({ error: { code: 'checkout_failed', details: { items: [{ itemId: sqlItem, code: 'voucher_used' }] } } });
    expect(await seatsTaken(java)).toBe(0);
    expect(await seatsTaken(sql)).toBe(0);
    expect(await Booking.countDocuments({ learner: id['gus'] })).toBe(0);
    expect(await balanceOf(id['gus']!)).toBe(200);

    const after = (await as('gus').get('/cart')).body as CartBody;
    expect(after.cart.items.map((i) => i.problem?.code ?? null)).toEqual([null, 'voucher_unavailable']);
    await as('gus').patch(`/cart/items/${sqlItem}`, { voucherItemId: null });
    const done = await as('gus').post('/cart/checkout', { expectedTotalHoney: 160 });
    expect(done.status, JSON.stringify(done.body)).toBe(200);
    expect(done.body).toMatchObject({ wallet: { balance: 40 }, cart: { items: [] } });
    expect((done.body as { bookings: unknown[] }).bookings).toHaveLength(2);
  });

  it('only ever touches your own cart', async () => {
    const slotId = await addSlot(id['maria']!, id['java']!);
    const itemId = ((await as('ana').post('/cart/items', { slotId })).body as CartBody).cart.items[0]!.id;
    const fays = await addVoucher(id['fay']!, 'Fay’s voucher', { honeyOff: 5 });

    expect((await as('ana').patch(`/cart/items/${itemId}`, { voucherItemId: fays })).status).toBe(404);
    expect((await as('ben').patch(`/cart/items/${itemId}`, { voucherItemId: null })).status).toBe(404);
    expect((await as('ben').delete(`/cart/items/${itemId}`)).status).toBe(404);
    expect((await as('ben').post('/cart/checkout', { itemIds: [itemId] })).status).toBe(404);
    expect(((await as('ana').get('/cart')).body as CartBody).cart.items.map((i) => i.id)).toEqual([itemId]);
  });
});

describe('slots nobody closed (Q2, Q3)', () => {
  it('refunds a slot the tutor never started, and pays for a live one nobody ended', async () => {
    const noShow = await addSlot(id['maria']!, id['java']!, { inHours: 1 });
    const forgot = await addSlot(id['jorge']!, id['sql']!, { inHours: 1 });
    await bookSlot(t.deps, id['dana']!, { slotId: oid(noShow) });
    await bookSlot(t.deps, id['dana']!, { slotId: oid(forgot) });
    await Slot.updateOne({ _id: forgot }, { $set: { status: 'live' } });
    const danaBefore = await balanceOf(id['dana']!);
    const jorgeBefore = await getWallet(id['jorge']!);

    t.clock.advance(2.5 * HOUR); // both ended half an hour ago
    await autoCloseSlots(t.deps);
    expect(await Slot.findById(noShow).lean()).toMatchObject({ status: 'cancelled' });
    expect(await Booking.findOne({ slot: noShow }).lean()).toMatchObject({ status: 'cancelled', escrow: 'refunded', cancelledBy: 'system' });
    expect(await balanceOf(id['dana']!)).toBe(danaBefore + 100);
    expect(await Slot.findById(forgot).lean()).toMatchObject({ status: 'live' }); // the tutor may still end it

    t.clock.advance(2 * HOUR); // AUTO_COMPLETE_AFTER_HOURS (2) after its end
    await autoCloseSlots(t.deps);
    expect(await Slot.findById(forgot).lean()).toMatchObject({ status: 'completed' });
    expect(await Booking.findOne({ slot: forgot }).lean()).toMatchObject({ status: 'completed', escrow: 'released' });
    expect(await getWallet(id['jorge']!)).toMatchObject({ balance: jorgeBefore.balance + 60, cashable: jorgeBefore.cashable + 60 });
    expect(await balanceOf(id['dana']!)).toBe(danaBefore + 100);
  });
});

describe('the ledger', () => {
  it('still matches every wallet after all of the above', async () => {
    expect((await auditLedger()).drift).toEqual([]);
  });
});
