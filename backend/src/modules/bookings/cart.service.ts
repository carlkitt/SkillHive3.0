import type { Types } from 'mongoose';
import { z } from 'zod';
import type { Deps } from '../../deps.js';
import { withTransaction } from '../../db/connect.js';
import { AppError, badRequest, conflict, notFound } from '../../lib/errors.js';
import { objectIdSchema } from '../../http/validate.js';
import type { BookingDoc } from '../../models/booking.js';
import { Cart } from '../../models/cart.js';
import { InventoryItem } from '../../models/inventory-item.js';
import { toSlotView, type SlotView } from '../catalog/presenter.js';
import { topicPrice } from '../tutor/pricing.js';
import { toPublicUser, type PublicUser } from '../users/presenter.js';
import { getWallet, notEnoughHoney, type WalletState } from '../wallet/wallet.service.js';
import { announceBooked, bookInSession, bookingContext, slotProblem, toBookingViews, type BookingView, type Problem } from './bookings.service.js';
import { discountFor, findOwnedVoucher, toVoucherView, type VoucherView } from './vouchers.js';

/**
 * HiveCart: saved on the server, so it is the same on every device. Seats are taken only at
 * checkout. The cart flags items that can't be booked any more (full, started, voucher gone);
 * checkout books the chosen items all together or none of them.
 */

const MAX_ITEMS = 20;

export const addCartItemSchema = z.object({ slotId: objectIdSchema, voucherItemId: objectIdSchema.optional() });
export const updateCartItemSchema = z.object({ voucherItemId: objectIdSchema.nullable() });
export const checkoutSchema = z.object({
  /** The items to pay for (the app leaves out flagged ones); all items when omitted. */
  itemIds: z.array(objectIdSchema).min(1).max(MAX_ITEMS).optional(),
  /** The total the learner was shown; if it changed since, nothing is booked. */
  expectedTotalHoney: z.number().int().min(0).optional(),
});

export interface CartItemView {
  id: string;
  slot: SlotView | null;
  session: { id: string; title: string } | null;
  tutor: PublicUser | null;
  voucher: (VoucherView & { discountHoney: number }) | null;
  priceHoney: number;
  discountHoney: number;
  paidHoney: number;
  /** Set when this item can't be booked right now; it isn't counted in the total. */
  problem: Problem | null;
  addedAt: string;
}

export interface CartView {
  items: CartItemView[];
  /** What "Pay N Honey" charges: every item without a problem. */
  payableTotalHoney: number;
  balance: number;
  shortBy: number;
}

interface CartItem {
  _id: Types.ObjectId;
  slot: Types.ObjectId;
  voucherItem?: Types.ObjectId | null;
  addedAt: Date;
}

async function cartItems(userId: string): Promise<CartItem[]> {
  const cart = await Cart.findOne({ user: userId }).lean();
  return (cart?.items ?? []);
}

async function buildView(deps: Deps, userId: string, items: CartItem[]): Promise<CartView> {
  const now = deps.now();
  const ctx = await bookingContext(
    items.map((i) => i.slot),
    userId,
  );
  const voucherIds = items.flatMap((i) => (i.voucherItem ? [i.voucherItem] : []));
  const vouchers = new Map(
    (await InventoryItem.find({ _id: { $in: voucherIds }, owner: userId, kind: 'voucher' }).lean()).map((v) => [String(v._id), v]),
  );
  const usedInCart = new Set<string>();

  const views = items.map((item): CartItemView => {
    const slot = ctx.slot(item.slot);
    const ts = slot ? ctx.session(slot) : undefined;
    const tutor = slot ? ctx.tutor(slot) : undefined;
    let problem = slotProblem(slot, slot ? ctx.open(slot) : false, userId, ctx.booked(item.slot), now);

    let voucher: (typeof vouchers extends Map<string, infer V> ? V : never) | undefined;
    if (item.voucherItem) {
      const v = vouchers.get(String(item.voucherItem));
      if (!v || v.status !== 'owned') {
        problem ??= { code: 'voucher_unavailable', message: 'This voucher can’t be used any more. Remove it or pick another.' };
      } else if (usedInCart.has(String(v._id))) {
        problem ??= { code: 'voucher_repeated', message: 'This voucher is already on another session in your cart.' };
      } else {
        usedInCart.add(String(v._id));
        voucher = v;
      }
    }
    const priceHoney = slot ? topicPrice(slot, ts) : 0;
    const discountHoney = discountFor(priceHoney, voucher?.voucher);
    return {
      id: String(item._id),
      slot: slot ? toSlotView(slot, ts?.priceHoney) : null,
      session: ts ? { id: String(ts._id), title: ts.title } : null,
      tutor: tutor ? toPublicUser(tutor) : null,
      voucher: voucher ? { ...toVoucherView(voucher), discountHoney } : null,
      priceHoney,
      discountHoney,
      paidHoney: priceHoney - discountHoney,
      problem,
      addedAt: item.addedAt.toISOString(),
    };
  });

  const payableTotalHoney = views.filter((v) => !v.problem).reduce((sum, v) => sum + v.paidHoney, 0);
  const { balance } = await getWallet(userId);
  return { items: views, payableTotalHoney, balance, shortBy: Math.max(0, payableTotalHoney - balance) };
}

export async function getCart(deps: Deps, userId: string): Promise<CartView> {
  return buildView(deps, userId, await cartItems(userId));
}

export async function addCartItem(deps: Deps, userId: string, input: z.infer<typeof addCartItemSchema>): Promise<CartView> {
  const ctx = await bookingContext([input.slotId], userId);
  const slot = ctx.slot(input.slotId);
  if (!slot) throw notFound('Slot not found.');
  const problem = slotProblem(slot, ctx.open(slot), userId, ctx.booked(slot._id), deps.now());
  if (problem) throw conflict(problem.code, problem.message);
  if (input.voucherItemId) await findOwnedVoucher(userId, input.voucherItemId);

  await Cart.updateOne({ user: userId }, { $setOnInsert: { user: userId, items: [] } }, { upsert: true });
  const added = await Cart.updateOne(
    // Not already in the cart, and the cart isn't full: checked in the same write.
    { user: userId, 'items.slot': { $ne: slot._id }, [`items.${MAX_ITEMS - 1}`]: { $exists: false } },
    { $push: { items: { slot: slot._id, voucherItem: input.voucherItemId, addedAt: deps.now() } } },
  );
  if (added.modifiedCount === 0) {
    const items = await cartItems(userId);
    if (items.some((i) => i.slot.equals(slot._id))) throw conflict('already_in_cart', 'This slot is already in your HiveCart.');
    throw conflict('cart_full', `HiveCart holds up to ${MAX_ITEMS} sessions.`);
  }
  return getCart(deps, userId);
}

export async function updateCartItem(
  deps: Deps,
  userId: string,
  itemId: Types.ObjectId,
  input: z.infer<typeof updateCartItemSchema>,
): Promise<CartView> {
  if (input.voucherItemId) await findOwnedVoucher(userId, input.voucherItemId);
  const res = await Cart.updateOne(
    { user: userId, 'items._id': itemId },
    input.voucherItemId ? { $set: { 'items.$.voucherItem': input.voucherItemId } } : { $unset: { 'items.$.voucherItem': 1 } },
  );
  if (res.matchedCount === 0) throw notFound('Cart item not found.');
  return getCart(deps, userId);
}

export async function removeCartItem(deps: Deps, userId: string, itemId: Types.ObjectId): Promise<CartView> {
  const res = await Cart.updateOne({ user: userId, 'items._id': itemId }, { $pull: { items: { _id: itemId } } });
  if (res.matchedCount === 0) throw notFound('Cart item not found.');
  return getCart(deps, userId);
}

/**
 * Pays for the chosen items in one transaction: every one is booked, or none is and nothing is
 * charged. Problems found beforehand are listed per item; one that appears during checkout (the
 * last seat taken a moment earlier) is reported the same way.
 */
export async function checkout(
  deps: Deps,
  userId: string,
  input: z.infer<typeof checkoutSchema>,
): Promise<{ bookings: BookingView[]; wallet: WalletState; cart: CartView }> {
  const now = deps.now();
  const all = await cartItems(userId);
  const chosen = input.itemIds
    ? [...new Set(input.itemIds.map(String))].map((id) => {
        const item = all.find((i) => String(i._id) === id);
        if (!item) throw notFound('Cart item not found.');
        return item;
      })
    : all;
  if (chosen.length === 0) throw badRequest('cart_empty', 'Your HiveCart is empty.');

  const view = await buildView(deps, userId, chosen);
  const blocked = view.items.filter((i) => i.problem);
  if (blocked.length > 0) {
    throw conflict('checkout_blocked', 'Some sessions in your cart can’t be booked. Nothing was charged.', {
      items: blocked.map((i) => ({ itemId: i.id, ...i.problem })),
    });
  }
  const total = view.payableTotalHoney;
  if (input.expectedTotalHoney !== undefined && input.expectedTotalHoney !== total) {
    throw conflict('price_changed', `The total is now ${total} Honey. Please check your cart and try again.`, { totalHoney: total });
  }
  if (total > view.balance) throw notEnoughHoney(total - view.balance, view.balance);

  const paidFor = new Map(view.items.map((i) => [i.id, i.paidHoney]));
  const result = await withTransaction(async (session) => {
    const bookings: BookingDoc[] = [];
    let wallet: WalletState | undefined;
    for (const item of chosen) {
      try {
        const booked = await bookInSession(
          deps,
          session,
          userId,
          { slotId: item.slot, voucherItemId: item.voucherItem, expectedPaidHoney: paidFor.get(String(item._id)) },
          now,
        );
        bookings.push(booked.booking);
        wallet = booked.wallet ?? wallet;
      } catch (err) {
        if (err instanceof AppError && err.status < 500 && err.code !== 'not_enough_honey') {
          throw conflict('checkout_failed', 'One of your sessions could not be booked. Nothing was charged.', {
            items: [{ itemId: String(item._id), code: err.code, message: err.message }],
          });
        }
        throw err;
      }
    }
    await Cart.updateOne({ user: userId }, { $pull: { items: { _id: { $in: chosen.map((i) => i._id) } } } }, { session });
    return { bookings, wallet };
  });

  await announceBooked(deps, result.bookings, result.wallet);
  return {
    bookings: await toBookingViews(deps, result.bookings),
    wallet: result.wallet ?? (await getWallet(userId)),
    cart: await getCart(deps, userId),
  };
}
