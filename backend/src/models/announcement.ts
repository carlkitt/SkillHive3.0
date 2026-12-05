import { model, Schema, type InferSchemaType, type Types } from 'mongoose';
import { wholeNumber } from './common.js';

export const ANNOUNCEMENT_AUDIENCES = ['all', 'learners', 'tutors'] as const;
export type AnnouncementAudience = (typeof ANNOUNCEMENT_AUDIENCES)[number];

/**
 * A message from SkillHive to many users at once (exam-week schedule, maintenance). It is
 * delivered as one notification per recipient; this record is the admin's sent list.
 */
const announcementSchema = new Schema(
  {
    title: { type: String, required: true, trim: true, maxlength: 120 },
    body: { type: String, required: true, trim: true, maxlength: 500 },
    /** learners: Apprentice Bees (not tutors) · tutors: Forager Bees · all: both. */
    audience: { type: String, enum: ANNOUNCEMENT_AUDIENCES, required: true },
    /** Only students of this college, when set. */
    college: { type: String, trim: true },
    sentBy: { type: Schema.Types.ObjectId, ref: 'User', required: true },
    recipientCount: wholeNumber(0),
  },
  { collection: 'announcements', timestamps: { createdAt: true, updatedAt: false } },
);

announcementSchema.index({ createdAt: -1 });

export type AnnouncementDoc = InferSchemaType<typeof announcementSchema> & { _id: Types.ObjectId; createdAt: Date };
export const Announcement = model('Announcement', announcementSchema);
