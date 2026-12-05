import request from 'supertest';
import { afterAll, beforeAll, describe, expect, it } from 'vitest';
import { Booking } from '../src/models/booking.js';
import { Cart } from '../src/models/cart.js';
import { Cashout } from '../src/models/cashout.js';
import { Category } from '../src/models/category.js';
import { Conversation } from '../src/models/conversation.js';
import { FeaturedTutor } from '../src/models/featured-tutor.js';
import { InventoryItem } from '../src/models/inventory-item.js';
import { Registration } from '../src/models/registration.js';
import { Review } from '../src/models/review.js';
import { RosterStudent } from '../src/models/roster-student.js';
import { ShopItem } from '../src/models/shop-item.js';
import { Slot } from '../src/models/slot.js';
import { TutoringSession } from '../src/models/tutoring-session.js';
import { User } from '../src/models/user.js';
import { DEMO_ADMIN, DEMO_PASSWORD, SeedError, seedDemo, type SeedReport } from '../src/modules/demo/seed.js';
import { setupTestApp, type TestHarness } from './helpers/app.js';
import { bearer, loginAs } from './helpers/factories.js';

let t: TestHarness;
let report: SeedReport;

beforeAll(async () => {
  t = await setupTestApp();
  report = await seedDemo(t.deps);
}, 120_000);

afterAll(async () => {
  await t.close();
});

describe('demo seed', () => {
  it('fills the database: people, catalog, past and upcoming classes, shop, chats, sign-ups', async () => {
    expect(report.accounts).toHaveLength(10);
    expect(await User.countDocuments()).toBe(10);
    expect(await User.countDocuments({ roles: 'tutor' })).toBe(4);
    expect(await Category.countDocuments()).toBe(6);
    expect(await RosterStudent.countDocuments()).toBe(report.counts.rosterStudents);
    expect(await TutoringSession.countDocuments()).toBe(10);

    expect(await Slot.countDocuments({ status: 'completed' })).toBe(5);
    expect(await Slot.countDocuments({ status: 'scheduled', startsAt: { $gt: t.deps.now() } })).toBe(11);
    expect(await Booking.countDocuments({ status: 'completed', escrow: 'released' })).toBe(12);
    expect(await Booking.countDocuments({ status: 'confirmed' })).toBe(report.counts.upcomingBookings);
    expect(await Review.countDocuments()).toBe(10);

    // Rico (level 1) has a full face-to-face class; Maria (level 7) is rated from her reviews.
    const rico = await User.findOne({ username: 'rico.tan' }).lean();
    const full = await Slot.findOne({ tutor: rico!._id, status: 'scheduled', mode: 'face_to_face' }).lean();
    expect(full).toMatchObject({ capacity: 2, bookedCount: 2 });
    const maria = await User.findOne({ username: 'maria.santos' }).lean();
    expect(maria).toMatchObject({ level: 7, tutorProfile: { gcash: { number: '09000000142' } } });
    expect(maria!.tutorProfile?.headline).toBe('Patient programming tutor for first and second years');
    expect(await Cashout.countDocuments({ tutor: maria!._id, status: 'requested' })).toBe(1);

    const ana = await User.findOne({ username: 'ana.lopez' }).lean();
    const karen = await User.findOne({ username: 'karen.villanueva' }).lean();
    expect(String(karen!.referral?.referredBy)).toBe(String(ana!._id));
    expect(await User.findOne({ username: 'daniel.gomez' }).lean()).toMatchObject({ tutorApplication: { status: 'pending' } });

    expect(await ShopItem.countDocuments({ imagePath: { $exists: true } })).toBe(10);
    expect(await InventoryItem.countDocuments()).toBe(report.counts.purchases);
    expect(await FeaturedTutor.countDocuments()).toBe(2);
    expect(await Conversation.countDocuments()).toBe(3);
    expect((await Cart.findOne({ user: (await User.findOne({ username: 'miguel.bautista' }).lean())!._id }).lean())?.items).toHaveLength(1);

    // The waiting sign-ups: an exact roster match, a rough one, and none.
    const pending = await Registration.find({ status: 'pending' }).lean();
    const score = (username: string) => pending.find((r) => r.username === username)!.bestScore;
    expect(pending).toHaveLength(3);
    expect(score('paolo.reyes')).toBeGreaterThan(score('bea.dizon'));
    expect(score('bea.dizon')).toBeGreaterThan(score('mark.javier'));
  });

  it('the demo accounts sign in with the shared password, and the ledgers balance', async () => {
    const maria = await loginAs(t.app, 'maria.santos', DEMO_PASSWORD);
    expect(maria.user.mustChangePassword).toBe(false);
    const ana = await loginAs(t.app, 'ana.lopez', DEMO_PASSWORD);
    const wallet = (await request(t.app).get('/api/v1/wallet').set('Authorization', bearer(ana.accessToken))).body as { wallet: { balance: number } };
    expect(wallet.wallet.balance).toBeGreaterThan(0);
    const inventory = (await request(t.app).get('/api/v1/inventory').set('Authorization', bearer(ana.accessToken))).body as {
      borders: { name: string; equipped: boolean }[];
      vouchers: { voucher: { code: string } }[];
    };
    expect(inventory.borders).toMatchObject([{ name: 'Honeycomb Border', equipped: true }]);
    expect(inventory.vouchers).toMatchObject([{ voucher: { code: 'HIVE10' } }]);

    const admin = await loginAs(t.adminApp, DEMO_ADMIN, DEMO_PASSWORD);
    const audit = await request(t.adminApp).get('/api/v1/admin/ledger-audit').set('Authorization', bearer(admin.accessToken));
    expect(audit.status).toBe(200);
    expect(audit.body).toMatchObject({ clean: true });
  });

  it('refuses a database that already has data, and production', async () => {
    await expect(seedDemo(t.deps)).rejects.toThrow(SeedError);
    await expect(seedDemo({ ...t.deps, config: { ...t.config, isProduction: true } })).rejects.toThrow(/development/);
  });
});
