import type { Types } from 'mongoose';
import { z } from 'zod';
import type { Deps } from '../../deps.js';
import { duplicateKeyField } from '../../db/errors.js';
import { badRequest, conflict, notFound } from '../../lib/errors.js';
import { InventoryItem } from '../../models/inventory-item.js';
import { Mission, MISSION_EVENTS, MISSION_PERIODS, type MissionDoc } from '../../models/mission.js';
import { ShopItem, SHOP_ITEM_KINDS, type ShopItemDoc } from '../../models/shop-item.js';
import type { AdminContext } from '../admin/context.js';
import { recordAudit } from '../audit/audit.service.js';
import { IMAGE_PRESETS } from '../files/storage.js';
import { avatarUrl } from '../users/presenter.js';

/**
 * The admin Catalog page, gamification side: shop items (borders, badges, vouchers) with their
 * art, and the daily and weekly missions.
 */

// ---------------------------------------------------------------------------------------------
// Shop items

const voucherSchema = z
  .object({
    percentOff: z.number().int().min(1).max(100).optional(),
    honeyOff: z.number().int().min(1).max(100_000).optional(),
    code: z.string().trim().toUpperCase().max(30).optional(),
  })
  .strict()
  .refine((v) => (v.percentOff === undefined) !== (v.honeyOff === undefined), {
    message: 'Give either a percentage off or a number of Honey off, not both.',
  });

const shopItemFields = {
  name: z.string().trim().min(2).max(80),
  description: z.string().trim().max(300),
  pricePoints: z.number().int().min(0).max(1_000_000),
  minLevel: z.number().int().min(1).max(100),
  voucher: voucherSchema,
  active: z.boolean(),
  sortOrder: z.number().int().min(0).max(10_000),
};

export const createShopItemSchema = z
  .object({ kind: z.enum(SHOP_ITEM_KINDS), ...shopItemFields })
  .partial({ description: true, minLevel: true, voucher: true, active: true, sortOrder: true })
  .strict()
  .refine((v) => (v.kind === 'voucher') === (v.voucher !== undefined), {
    message: 'Vouchers need their terms (percentOff or honeyOff); borders and badges have none.',
    path: ['voucher'],
  });
export const updateShopItemSchema = z.object(shopItemFields).partial().strict();

export interface AdminShopItemView {
  id: string;
  kind: string;
  name: string;
  description?: string;
  imageUrl: string | null;
  pricePoints: number;
  minLevel: number;
  voucher?: { percentOff?: number; honeyOff?: number; code?: string };
  active: boolean;
  sortOrder: number;
  /** How many have been bought. */
  sold: number;
}

async function shopViews(items: ShopItemDoc[]): Promise<AdminShopItemView[]> {
  const sold = await InventoryItem.aggregate<{ _id: Types.ObjectId; n: number }>([
    { $match: { item: { $in: items.map((i) => i._id) } } },
    { $group: { _id: '$item', n: { $sum: 1 } } },
  ]);
  const soldById = new Map(sold.map((s) => [String(s._id), s.n]));
  return items.map((i) => ({
    id: String(i._id),
    kind: i.kind,
    name: i.name,
    description: i.description ?? undefined,
    imageUrl: avatarUrl(i.imagePath),
    pricePoints: i.pricePoints,
    minLevel: i.minLevel,
    voucher: i.voucher
      ? { percentOff: i.voucher.percentOff ?? undefined, honeyOff: i.voucher.honeyOff ?? undefined, code: i.voucher.code ?? undefined }
      : undefined,
    active: i.active,
    sortOrder: i.sortOrder,
    sold: soldById.get(String(i._id)) ?? 0,
  }));
}

export async function listAdminShopItems(): Promise<AdminShopItemView[]> {
  return shopViews(await ShopItem.find().sort({ kind: 1, sortOrder: 1, minLevel: 1, _id: 1 }).lean());
}

async function oneShopView(id: Types.ObjectId): Promise<AdminShopItemView> {
  const item = await ShopItem.findById(id).lean();
  if (!item) throw notFound('Shop item not found.');
  return (await shopViews([item]))[0]!;
}

export async function createShopItem(input: z.infer<typeof createShopItemSchema>, ctx: AdminContext): Promise<AdminShopItemView> {
  const [created] = await ShopItem.create([input]);
  await recordAudit({
    actor: ctx.adminId,
    actorRoles: ['admin'],
    action: 'shop_item.created',
    target: { kind: 'shopItem', id: created!._id },
    details: { kind: input.kind, name: input.name, pricePoints: input.pricePoints },
    ...ctx.meta,
  });
  return oneShopView(created!._id);
}

/**
 * Edits an item. Things already bought keep what they were bought with: a voucher's terms are
 * copied into the learner's inventory, so a new discount applies to new purchases only.
 */
export async function updateShopItem(id: Types.ObjectId, input: z.infer<typeof updateShopItemSchema>, ctx: AdminContext): Promise<AdminShopItemView> {
  if (Object.keys(input).length === 0) throw badRequest('nothing_to_change', 'Change at least one field.');
  const current = await ShopItem.findById(id).select({ kind: 1 }).lean();
  if (!current) throw notFound('Shop item not found.');
  if (input.voucher && current.kind !== 'voucher') throw badRequest('not_a_voucher', 'Only vouchers have discount terms.');
  await ShopItem.updateOne({ _id: id }, { $set: input }, { runValidators: true });
  await recordAudit({
    actor: ctx.adminId,
    actorRoles: ['admin'],
    action: 'shop_item.updated',
    target: { kind: 'shopItem', id },
    details: { changes: input },
    ...ctx.meta,
  });
  return oneShopView(id);
}

/**
 * Sets the item's picture (PNG with transparency works: it is kept as WebP with alpha). The old
 * file stays on disk, because borders and badges already bought still show it.
 */
export async function setShopItemImage(deps: Deps, id: Types.ObjectId, image: Buffer, ctx: AdminContext): Promise<AdminShopItemView> {
  if (!(await ShopItem.exists({ _id: id }))) throw notFound('Shop item not found.');
  const stored = await deps.storage.saveImage(image, IMAGE_PRESETS.shopItem);
  await ShopItem.updateOne({ _id: id }, { $set: { imagePath: stored } });
  await recordAudit({
    actor: ctx.adminId,
    actorRoles: ['admin'],
    action: 'shop_item.image_set',
    target: { kind: 'shopItem', id },
    details: { imagePath: stored },
    ...ctx.meta,
  });
  return oneShopView(id);
}

// ---------------------------------------------------------------------------------------------
// Missions

const missionFields = {
  title: z.string().trim().min(3).max(80),
  target: z.number().int().min(1).max(1000),
  rewardPoints: z.number().int().min(0).max(100_000),
  rewardXp: z.number().int().min(0).max(100_000),
  audience: z.enum(['all', 'tutor']),
  active: z.boolean(),
  sortOrder: z.number().int().min(0).max(10_000),
};

export const createMissionSchema = z
  .object({
    key: z
      .string()
      .trim()
      .toLowerCase()
      .regex(/^[a-z0-9]+(?:-[a-z0-9]+)*$/, 'Use lower-case letters, digits and dashes, e.g. "weekly-review-3".')
      .max(40),
    period: z.enum(MISSION_PERIODS),
    event: z.enum(MISSION_EVENTS),
    ...missionFields,
  })
  .partial({ audience: true, active: true, sortOrder: true })
  .strict();

/** The period and event can't change: progress already counted belongs to them. */
export const updateMissionSchema = z.object(missionFields).partial().strict();

export interface AdminMissionView {
  id: string;
  key: string;
  title: string;
  period: string;
  event: string;
  target: number;
  rewardPoints: number;
  rewardXp: number;
  audience: string;
  active: boolean;
  sortOrder: number;
}

function toAdminMissionView(m: MissionDoc): AdminMissionView {
  return {
    id: String(m._id),
    key: m.key,
    title: m.title,
    period: m.period,
    event: m.event,
    target: m.target,
    rewardPoints: m.rewardPoints,
    rewardXp: m.rewardXp,
    audience: m.audience ?? 'all',
    active: m.active,
    sortOrder: m.sortOrder,
  };
}

export async function listAdminMissions(): Promise<AdminMissionView[]> {
  return (await Mission.find().sort({ period: 1, sortOrder: 1, _id: 1 }).lean()).map(toAdminMissionView);
}

export async function createMission(input: z.infer<typeof createMissionSchema>, ctx: AdminContext): Promise<AdminMissionView> {
  let created;
  try {
    const sortOrder = input.sortOrder ?? ((await Mission.findOne().sort({ sortOrder: -1 }).select({ sortOrder: 1 }).lean())?.sortOrder ?? 0) + 1;
    [created] = await Mission.create([{ audience: 'all', active: true, ...input, sortOrder }]);
  } catch (err) {
    if (duplicateKeyField(err) === 'key') throw conflict('mission_key_taken', 'Another mission already uses this key.');
    throw err;
  }
  if (!created) throw new Error('Nothing was created');
  await recordAudit({
    actor: ctx.adminId,
    actorRoles: ['admin'],
    action: 'mission.created',
    target: { kind: 'mission', id: created._id },
    details: { key: input.key, event: input.event, period: input.period },
    ...ctx.meta,
  });
  return toAdminMissionView(created.toObject());
}

/** Edits a mission. A changed target or reward counts from now on; rewards already claimed stay. */
export async function updateMission(id: Types.ObjectId, input: z.infer<typeof updateMissionSchema>, ctx: AdminContext): Promise<AdminMissionView> {
  if (Object.keys(input).length === 0) throw badRequest('nothing_to_change', 'Change at least one field.');
  const updated = await Mission.findByIdAndUpdate(id, { $set: input }, { returnDocument: 'after', runValidators: true }).lean();
  if (!updated) throw notFound('Mission not found.');
  await recordAudit({
    actor: ctx.adminId,
    actorRoles: ['admin'],
    action: 'mission.updated',
    target: { kind: 'mission', id },
    details: { key: updated.key, changes: input },
    ...ctx.meta,
  });
  return toAdminMissionView(updated);
}
