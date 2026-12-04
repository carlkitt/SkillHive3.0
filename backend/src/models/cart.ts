import { model, Schema, type InferSchemaType, type Types } from 'mongoose';

/**
 * HiveCart, saved on the server so it is the same on every device. Seats are taken only at
 * checkout; until then a slot can fill up, and the cart flags it.
 */
const cartSchema = new Schema(
  {
    user: { type: Schema.Types.ObjectId, ref: 'User', required: true },
    items: {
      type: [
        new Schema(
          {
            slot: { type: Schema.Types.ObjectId, ref: 'Slot', required: true },
            voucherItem: { type: Schema.Types.ObjectId, ref: 'InventoryItem' },
            addedAt: { type: Date, required: true },
          },
          { _id: true },
        ),
      ],
      default: [],
    },
  },
  { collection: 'carts', timestamps: true },
);

cartSchema.index({ user: 1 }, { unique: true });

export type CartDoc = InferSchemaType<typeof cartSchema> & { _id: Types.ObjectId };
export const Cart = model('Cart', cartSchema);
