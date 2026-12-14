import { model, Schema, type InferSchemaType, type Types } from 'mongoose';
import { ROLES, wholeNumber } from './common.js';

const equippedSchema = new Schema(
  {
    item: { type: Schema.Types.ObjectId, ref: 'InventoryItem', required: true },
    name: { type: String, required: true },
    imagePath: { type: String },
  },
  { _id: false },
);

/**
 * One document per person (proposal page 5): profile, roles, Honey wallet, points, XP and the
 * tutor profile. One ID everywhere, replacing v1's user_id / student_id_no / tutors.id.
 */
const userSchema = new Schema(
  {
    username: { type: String, required: true, lowercase: true, trim: true },
    // Never loaded unless asked for with .select('+passwordHash').
    passwordHash: { type: String, required: true, select: false },
    // Stored normalised: upper-case, no spaces or dashes. Admin accounts have none.
    studentId: { type: String, trim: true },
    fullName: { type: String, required: true, trim: true },
    email: { type: String, trim: true, lowercase: true },
    college: { type: String, trim: true },
    course: { type: String, trim: true },
    yearLevel: { type: Number, min: 1, max: 6 },
    bio: { type: String, trim: true, maxlength: 500 },

    roles: { type: [{ type: String, enum: ROLES }], default: ['learner'] },
    status: { type: String, enum: ['active', 'deactivated'], default: 'active' },
    mustChangePassword: { type: Boolean, default: false },
    // Bumped on password change or deactivation: every access token issued before it stops working.
    tokenVersion: wholeNumber(0),

    avatarPath: { type: String },
    // Copied from the inventory item when equipped, so every avatar shows it without a lookup.
    equipped: {
      border: { type: equippedSchema },
      badge: { type: equippedSchema },
    },

    // Only walletService changes these, inside a transaction with a ledger line (BUILD_PLAN §7).
    wallet: {
      balance: wholeNumber(0),
      cashable: wholeNumber(0),
      cashoutHeld: wholeNumber(0),
    },
    // Only the points service changes points, with a pointsLedger line; XP and level only grow.
    points: wholeNumber(0),
    /** Every point ever earned (spending doesn't lower it): the Hall of Fame. */
    pointsEarned: wholeNumber(0),
    xp: wholeNumber(0),
    level: { ...wholeNumber(1), min: 1 },
    /** Sessions completed as a learner (tutors' taught sessions are tutorProfile.sessionsDone). */
    sessionsAttended: wholeNumber(0),

    tutorProfile: {
      headline: { type: String, trim: true, maxlength: 120 },
      skills: { type: [String], default: undefined },
      categories: { type: [{ type: Schema.Types.ObjectId, ref: 'Category' }], default: undefined },
      ratingAvg: { type: Number, min: 0, max: 5 },
      ratingCount: wholeNumber(0),
      sessionsDone: wholeNumber(0),
      /** Active follows; changed in the same transaction as the follow (FEED_PLAN). */
      followerCount: wholeNumber(0),
      approvedAt: { type: Date },
      gcash: {
        number: { type: String, trim: true },
        name: { type: String, trim: true },
      },
      // Bumped inside every slot change: two transactions changing one tutor's schedule at
      // once conflict, so the overlap check can't be raced (see modules/tutor/slots.service.ts).
      scheduleVersion: wholeNumber(0),
    },

    // "Apply as tutor" from an existing learner, reviewed in the admin app.
    tutorApplication: {
      status: { type: String, enum: ['pending', 'approved', 'rejected'] },
      headline: { type: String, trim: true, maxlength: 120 },
      skills: { type: [String], default: undefined },
      categories: { type: [{ type: Schema.Types.ObjectId, ref: 'Category' }], default: undefined },
      about: { type: String, trim: true, maxlength: 1000 },
      submittedAt: { type: Date },
      review: {
        by: { type: Schema.Types.ObjectId, ref: 'User' },
        at: { type: Date },
        note: { type: String, trim: true, maxlength: 1000 },
      },
    },

    referral: {
      code: { type: String, uppercase: true, trim: true },
      referredBy: { type: Schema.Types.ObjectId, ref: 'User' },
    },

    registration: { type: Schema.Types.ObjectId, ref: 'Registration' },
    lastLoginAt: { type: Date },
    legacy: {
      v1UserId: { type: Number },
    },
  },
  { collection: 'users', timestamps: true },
);

userSchema.index({ username: 1 }, { unique: true });
userSchema.index({ studentId: 1 }, { unique: true, partialFilterExpression: { studentId: { $type: 'string' } } });
userSchema.index({ 'referral.code': 1 }, { unique: true, partialFilterExpression: { 'referral.code': { $type: 'string' } } });
userSchema.index({ fullName: 1 });
userSchema.index({ roles: 1, status: 1 });
userSchema.index({ 'tutorApplication.status': 1, 'tutorApplication.submittedAt': 1 });
userSchema.index({ pointsEarned: -1 });

export type UserDoc = InferSchemaType<typeof userSchema> & { _id: Types.ObjectId };
export const User = model('User', userSchema);
