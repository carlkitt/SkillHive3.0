import { model, Schema, type InferSchemaType, type Types } from 'mongoose';
import { wholeNumber } from './common.js';

export const SHOP_ITEM_KINDS = ['border', 'badge', 'voucher'] as const;
export type ShopItemKind = (typeof SHOP_ITEM_KINDS)[number];

/**
 * Something learners buy with points: a hexagon border, a badge, or a voucher that takes Honey
 * off a booking (funded by SkillHive). Buying comes in Phase 5; vouchers are used from Phase 4.
 */
export const voucherTermsSchema = new Schema(
  {
    /** 1–100 % off the price, rounded down to whole Honey… */
    percentOff: { type: Number, min: 1, max: 100 },
    /** …or a fixed number of Honey off. One of the two. */
    honeyOff: { type: Number, min: 1 },
    /** Shown to the learner, e.g. "SUMMER10". */
    code: { type: String, trim: true, uppercase: true, maxlength: 30 },
  },
  { _id: false },
);

const shopItemSchema = new Schema(
  {
    kind: { type: String, enum: SHOP_ITEM_KINDS, required: true },
    name: { type: String, required: true, trim: true, maxlength: 80 },
    description: { type: String, trim: true, maxlength: 300 },
    imagePath: { type: String },
    pricePoints: wholeNumber(0),
    minLevel: { ...wholeNumber(1), min: 1 },
    voucher: { type: voucherTermsSchema },
    active: { type: Boolean, default: true },
    sortOrder: wholeNumber(0),
  },
  { collection: 'shopItems', timestamps: true },
);

shopItemSchema.index({ active: 1, kind: 1, sortOrder: 1 });

export type ShopItemDoc = InferSchemaType<typeof shopItemSchema> & { _id: Types.ObjectId };
export const ShopItem = model('ShopItem', shopItemSchema);
