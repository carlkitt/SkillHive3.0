import { model, Schema, type InferSchemaType, type Types } from 'mongoose';
import { wholeNumber } from './common.js';
import type { ReactionKind } from './reaction.js';

/** A session has at most this many pictures (FEED_PLAN F8). */
export const MAX_SESSION_IMAGES = 6;

/** A picture of what the session teaches. Files: sessions/<name>-card.webp and -full.webp. */
const sessionImageSchema = new Schema({
  /** The random part of both file names. */
  name: { type: String, required: true },
  /** Of the full-size file; the card file has the same shape. */
  width: { ...wholeNumber(1), min: 1 },
  height: { ...wholeNumber(1), min: 1 },
  /** The picture's main colour (#rrggbb), painted while it loads. */
  color: { type: String, required: true },
  addedAt: { type: Date, required: true },
});

/** One count per reaction kind, spelled out so the document's type has each one. */
const reactionCounts = {
  like: wholeNumber(0),
  love: wholeNumber(0),
  haha: wholeNumber(0),
  wow: wholeNumber(0),
  sad: wholeNumber(0),
} satisfies Record<ReactionKind, unknown>;

/**
 * What a tutor offers ("Java Fundamentals"). Learners book one of its dated slots (topics), each
 * at its own price. Collection "sessions"; called TutoringSession in code so it isn't confused
 * with a MongoDB client session (transactions).
 */
const tutoringSessionSchema = new Schema(
  {
    tutor: { type: Schema.Types.ObjectId, ref: 'User', required: true },
    category: { type: Schema.Types.ObjectId, ref: 'Category', required: true },
    title: { type: String, required: true, trim: true, maxlength: 80 },
    description: { type: String, trim: true, maxlength: 2000, default: '' },
    skills: { type: [{ type: String, trim: true, maxlength: 40 }], default: [] },
    // The lowest price among its open topics (slots), in whole Honey: the "from" price on cards and
    // what the price sorts use. Kept up to date as topics open, change and close (pricing.ts); it
    // keeps its last value when none is open. Absent until the first topic opens. Slots opened
    // before topics had their own prices cost this.
    priceHoney: {
      type: Number,
      min: 1,
      validate: { validator: Number.isInteger, message: 'priceHoney must be a whole number' },
    },

    // Kept up to date by reviews and completed slots (Phase 5 / Phase 4).
    ratingAvg: { type: Number, min: 0, max: 5 },
    ratingCount: wholeNumber(0),
    completedCount: wholeNumber(0),

    active: { type: Boolean, default: true },

    // The feed (FEED_PLAN). A session is posted when its first times open and moves back to the
    // top when more are added; never before it has any.
    postedAt: { type: Date },
    post: {
      kind: { type: String, enum: ['new_session', 'new_times'] },
      /** How many times that post opened. */
      newTimes: { type: Number, min: 0 },
    },
    /** Followers are told about a post at most once every few hours per session. */
    followersNotifiedAt: { type: Date },
    reactions: reactionCounts,
    reactionTotal: wholeNumber(0),
    /** In display order; the first is the cover. At most MAX_SESSION_IMAGES. */
    images: { type: [sessionImageSchema], default: [] },

    // Normalised title, skills, description and tutor name, for partial-word search. Internal.
    searchText: { type: String, default: '', select: false },
    legacy: { v1SessionId: { type: Number } },
  },
  { collection: 'sessions', timestamps: true },
);

tutoringSessionSchema.index({ category: 1, active: 1 });
tutoringSessionSchema.index({ tutor: 1, active: 1 });
// The feed: All, and Following (a tutor's posts), newest first, by cursor.
tutoringSessionSchema.index({ active: 1, postedAt: -1, _id: -1 });
tutoringSessionSchema.index({ tutor: 1, postedAt: -1, _id: -1 });
// The admin's newest-pictures list.
tutoringSessionSchema.index({ 'images.addedAt': -1 });

export type TutoringSessionDoc = InferSchemaType<typeof tutoringSessionSchema> & {
  _id: Types.ObjectId;
  createdAt: Date;
};
export const TutoringSession = model('TutoringSession', tutoringSessionSchema);
