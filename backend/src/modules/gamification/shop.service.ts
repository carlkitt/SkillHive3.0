import type { Types } from 'mongoose';
import { z } from 'zod';
import type { Deps } from '../../deps.js';
import { withTransaction } from '../../db/connect.js';
import { duplicateKeyField } from '../../db/errors.js';
import { AppError, conflict, notFound } from '../../lib/errors.js';
import { InventoryItem, type InventoryItemDoc } from '../../models/inventory-item.js';
import { ShopItem, type ShopItemKind } from '../../models/shop-item.js';
import { User } from '../../models/user.js';
import { avatarUrl } from '../users/presenter.js';
import { changePoints } from './points.service.js';

/**
 * The shop: borders, badges and vouchers bought with points (never Honey). Buying checks the
 * level and the points and adds the item in one server-side step, fixing v1's free-items bug.
 */

export const buySchema = z.object({
  /** The price the learner saw; if it changed since, nothing is bought. */
  expectedPricePoints: z.number().int().min(0).optional(),
});
export const unequipSchema = z.object({ kind: z.enum(['border', 'badge']) });

interface VoucherTermsView {
  percentOff?: number;
  honeyOff?: number;
  code?: string;
}

const voucherTerms = (v: { percentOff?: number | null; honeyOff?: number | null; code?: string | null } | null | undefined) =>
  v ? { percentOff: v.percentOff ?? undefined, honeyOff: v.honeyOff ?? undefined, code: v.code ?? undefined } : undefined;

export interface ShopItemView {
  id: string;
  kind: ShopItemKind;
  name: string;
  description?: string;
  imageUrl: string | null;
  pricePoints: number;
  minLevel: number;
  voucher?: VoucherTermsView;
  /** Your level is below minLevel. */
  locked: boolean;
  affordable: boolean;
  /** Borders and badges are owned once. */
  owned: boolean;
}

/** Everything on sale, with what the user can buy right now. */
export async function listShop(userId: string): Promise<{ points: number; level: number; items: ShopItemView[] }> {
  const user = await User.findById(userId).select({ points: 1, level: 1 }).lean();
  if (!user) throw notFound('User not found.');
  const items = await ShopItem.find({ active: true }).sort({ kind: 1, sortOrder: 1, minLevel: 1, _id: 1 }).lean();
  const owned = new Set(
    (await InventoryItem.find({ owner: userId, kind: { $in: ['border', 'badge'] } }).select({ item: 1 }).lean()).map((i) => String(i.item)),
  );
  return {
    points: user.points,
    level: user.level,
    items: items.map((i) => ({
      id: String(i._id),
      kind: i.kind,
      name: i.name,
      description: i.description ?? undefined,
      imageUrl: avatarUrl(i.imagePath),
      pricePoints: i.pricePoints,
      minLevel: i.minLevel,
      voucher: voucherTerms(i.voucher),
      locked: user.level < i.minLevel,
      affordable: user.points >= i.pricePoints,
      owned: i.kind !== 'voucher' && owned.has(String(i._id)),
    })),
  };
}

export interface InventoryItemView {
  id: string;
  kind: string;
  name: string;
  imageUrl: string | null;
  shopItemId?: string;
  status: string;
  equipped: boolean;
  voucher?: VoucherTermsView;
  usedAt?: string;
  acquiredAt: string;
}

function toInventoryView(i: InventoryItemDoc & { createdAt?: Date }, equippedIds: Set<string>): InventoryItemView {
  return {
    id: String(i._id),
    kind: i.kind,
    name: i.name,
    imageUrl: avatarUrl(i.imagePath),
    shopItemId: i.item ? String(i.item) : undefined,
    status: i.status,
    equipped: equippedIds.has(String(i._id)),
    voucher: voucherTerms(i.voucher),
    usedAt: i.usedAt?.toISOString(),
    acquiredAt: (i.createdAt ?? new Date(0)).toISOString(),
  };
}

async function equippedIdsOf(userId: string): Promise<Set<string>> {
  const user = await User.findById(userId).select({ equipped: 1 }).lean();
  return new Set([user?.equipped?.border?.item, user?.equipped?.badge?.item].filter(Boolean).map(String));
}

/**
 * Buys one item: level check, owned check, points (can't go below 0) and the new inventory item,
 * all in one transaction. Two taps at once on the same border buy it once.
 */
export async function buyShopItem(
  deps: Deps,
  userId: string,
  itemId: Types.ObjectId,
  input: z.infer<typeof buySchema>,
): Promise<{ item: InventoryItemView; points: number }> {
  const item = await withTransaction(async (session) => {
    const shopItem = await ShopItem.findOne({ _id: itemId, active: true }).session(session).lean();
    if (!shopItem) throw notFound('This item is no longer in the shop.');
    if (input.expectedPricePoints !== undefined && input.expectedPricePoints !== shopItem.pricePoints) {
      throw conflict('price_changed', `This now costs ${shopItem.pricePoints} points.`, { pricePoints: shopItem.pricePoints });
    }
    const user = await User.findById(userId).select({ level: 1 }).session(session).lean();
    if (!user) throw notFound('User not found.');
    if (user.level < shopItem.minLevel) {
      throw new AppError(403, 'level_too_low', `Reach Level ${shopItem.minLevel} to unlock ${shopItem.name}.`, {
        minLevel: shopItem.minLevel,
        level: user.level,
      });
    }

    const cosmetic = shopItem.kind !== 'voucher';
    let created: InventoryItemDoc;
    try {
      const [doc] = await InventoryItem.create(
        [
          {
            owner: userId,
            item: shopItem._id,
            kind: shopItem.kind,
            name: shopItem.name,
            imagePath: shopItem.imagePath,
            voucher: shopItem.voucher ?? undefined,
            ...(cosmetic ? { ownedKey: `${userId}:${String(shopItem._id)}` } : {}),
          },
        ],
        { session },
      );
      created = doc!.toObject();
    } catch (err) {
      if (duplicateKeyField(err) === 'ownedKey') throw conflict('already_owned', `You already own ${shopItem.name}.`);
      throw err;
    }
    if (shopItem.pricePoints > 0) {
      await changePoints(session, {
        userId,
        delta: -shopItem.pricePoints,
        reason: 'shop',
        key: `shop:${String(created._id)}`,
        ref: { kind: 'inventoryItem', id: created._id },
        note: shopItem.name,
      });
    }
    return created;
  });

  const points = (await User.findById(userId).select({ points: 1 }).lean())?.points ?? 0;
  deps.realtime.toUser(userId, 'points:updated', { points });
  return { item: toInventoryView(item, new Set()), points };
}

/** What the user owns: borders and badges (and which are on), and vouchers (unused first). */
export async function listInventory(userId: string): Promise<{ borders: InventoryItemView[]; badges: InventoryItemView[]; vouchers: InventoryItemView[] }> {
  const equipped = await equippedIdsOf(userId);
  const items = await InventoryItem.find({ owner: userId }).sort({ createdAt: -1, _id: -1 }).lean();
  const views = items.map((i) => toInventoryView(i, equipped));
  return {
    borders: views.filter((v) => v.kind === 'border'),
    badges: views.filter((v) => v.kind === 'badge'),
    vouchers: [...views.filter((v) => v.kind === 'voucher' && v.status === 'owned'), ...views.filter((v) => v.kind === 'voucher' && v.status !== 'owned')],
  };
}

/** Puts on a border or badge you own; it shows on your hexagon avatar everywhere. */
export async function equipItem(userId: string, inventoryId: Types.ObjectId) {
  const item = await InventoryItem.findOne({ _id: inventoryId, owner: userId }).lean();
  if (!item) throw notFound('Item not found.');
  if (item.kind !== 'border' && item.kind !== 'badge') throw conflict('not_equippable', 'Only borders and badges can be worn.');
  const user = await User.findByIdAndUpdate(
    userId,
    { $set: { [`equipped.${item.kind}`]: { item: item._id, name: item.name, imagePath: item.imagePath } } },
    { returnDocument: 'after', projection: { equipped: 1 } },
  ).lean();
  return equippedView(user?.equipped);
}

export async function unequipItem(userId: string, kind: 'border' | 'badge') {
  const user = await User.findByIdAndUpdate(userId, { $unset: { [`equipped.${kind}`]: 1 } }, { returnDocument: 'after', projection: { equipped: 1 } }).lean();
  return equippedView(user?.equipped);
}

type EquippedRow = { item: Types.ObjectId; name: string; imagePath?: string | null } | null | undefined;

function equippedView(e: { border?: EquippedRow; badge?: EquippedRow } | null | undefined) {
  const one = (x: EquippedRow) => (x ? { itemId: String(x.item), name: x.name, imageUrl: avatarUrl(x.imagePath) } : null);
  return { equipped: { border: one(e?.border), badge: one(e?.badge) } };
}
