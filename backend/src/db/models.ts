import type { Model } from 'mongoose';
import { ApprovalBatch } from '../models/approval-batch.js';
import { Booking } from '../models/booking.js';
import { Cart } from '../models/cart.js';
import { AuditLog } from '../models/audit-log.js';
import { Cashout } from '../models/cashout.js';
import { Category } from '../models/category.js';
import { FeaturedTutor } from '../models/featured-tutor.js';
import { HoneyTransaction } from '../models/honey-transaction.js';
import { InventoryItem } from '../models/inventory-item.js';
import { Payment } from '../models/payment.js';
import { ReconciliationLog } from '../models/reconciliation-log.js';
import { RefreshToken } from '../models/refresh-token.js';
import { Registration } from '../models/registration.js';
import { RosterStudent } from '../models/roster-student.js';
import { ShopItem } from '../models/shop-item.js';
import { Slot } from '../models/slot.js';
import { TutoringSession } from '../models/tutoring-session.js';
import { User } from '../models/user.js';
import { WebhookEvent } from '../models/webhook-event.js';

/** Every model, so collections and indexes exist before the first transaction touches them. */
export const allModels: Model<never>[] = [
  User,
  Registration,
  RosterStudent,
  ReconciliationLog,
  ApprovalBatch,
  AuditLog,
  RefreshToken,
  Category,
  FeaturedTutor,
  TutoringSession,
  Slot,
  Payment,
  HoneyTransaction,
  Cashout,
  WebhookEvent,
  ShopItem,
  InventoryItem,
  Booking,
  Cart,
] as unknown as Model<never>[];

/** Creates missing collections and indexes. Safe to run on every start; never drops anything. */
export async function initModels(): Promise<void> {
  for (const m of allModels) {
    await m.createCollection().catch((err: unknown) => {
      // 48 = NamespaceExists
      if ((err as { code?: number }).code !== 48) throw err;
    });
    await m.createIndexes();
  }
}
