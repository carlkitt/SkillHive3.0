import type { Model } from 'mongoose';
import { Announcement } from '../models/announcement.js';
import { AppRelease } from '../models/app-release.js';
import { ApprovalBatch } from '../models/approval-batch.js';
import { Booking } from '../models/booking.js';
import { Cart } from '../models/cart.js';
import { AuditLog } from '../models/audit-log.js';
import { Cashout } from '../models/cashout.js';
import { Category } from '../models/category.js';
import { Conversation } from '../models/conversation.js';
import { FeaturedTutor } from '../models/featured-tutor.js';
import { Follow } from '../models/follow.js';
import { HoneyTransaction } from '../models/honey-transaction.js';
import { InventoryItem } from '../models/inventory-item.js';
import { Message } from '../models/message.js';
import { Mission } from '../models/mission.js';
import { MissionProgress } from '../models/mission-progress.js';
import { Notification } from '../models/notification.js';
import { Payment } from '../models/payment.js';
import { PointsEntry } from '../models/points-entry.js';
import { Reaction } from '../models/reaction.js';
import { ReconciliationLog } from '../models/reconciliation-log.js';
import { RefreshToken } from '../models/refresh-token.js';
import { Registration } from '../models/registration.js';
import { Review } from '../models/review.js';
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
  Conversation,
  Message,
  Notification,
  Mission,
  MissionProgress,
  PointsEntry,
  Review,
  Announcement,
  AppRelease,
  Follow,
  Reaction,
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
