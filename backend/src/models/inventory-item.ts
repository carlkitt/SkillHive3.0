import { model, Schema, type InferSchemaType, type Types } from 'mongoose';
import { SHOP_ITEM_KINDS, voucherTermsSchema } from './shop-item.js';

/**
 * One thing a user owns from the shop. A voucher keeps a copy of its terms from the moment it
 * was bought, so a later change to the shop item doesn't change what the learner owns. A
 * voucher moves owned → used in one conditional update, so it can't be spent twice; a refund
 * moves it back (Q5).
 */
const inventoryItemSchema = new Schema(
  {
    owner: { type: Schema.Types.ObjectId, ref: 'User', required: true },
    item: { type: Schema.Types.ObjectId, ref: 'ShopItem' },
    kind: { type: String, enum: SHOP_ITEM_KINDS, required: true },
    name: { type: String, required: true, trim: true },
    imagePath: { type: String },
    voucher: { type: voucherTermsSchema },
    status: { type: String, enum: ['owned', 'used'], default: 'owned' },
    usedOn: {
      kind: { type: String },
      id: { type: Schema.Types.ObjectId },
    },
    usedAt: { type: Date },
    /** "<owner>:<shop item>" for borders and badges, which are owned once; vouchers can repeat. */
    ownedKey: { type: String },
  },
  { collection: 'inventoryItems', timestamps: true },
);

inventoryItemSchema.index({ owner: 1, status: 1, kind: 1 });
inventoryItemSchema.index({ ownedKey: 1 }, { unique: true, partialFilterExpression: { ownedKey: { $type: 'string' } } });

export type InventoryItemDoc = InferSchemaType<typeof inventoryItemSchema> & { _id: Types.ObjectId };
export const InventoryItem = model('InventoryItem', inventoryItemSchema);
