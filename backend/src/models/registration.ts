import { model, Schema, type InferSchemaType, type Types } from 'mongoose';

/**
 * A sign-up waiting for admin review (proposal page 5): replaces v1's pending_registrations,
 * verification_requests and reject_comments.
 */
const rosterMatchSchema = new Schema(
  {
    roster: { type: Schema.Types.ObjectId, ref: 'RosterStudent', required: true },
    score: { type: Number, required: true, min: 0, max: 100 },
    reasons: { type: [String], default: [] },
  },
  { _id: false },
);

const registrationSchema = new Schema(
  {
    // Stored normalised: upper-case, no spaces or dashes.
    studentId: { type: String, required: true, trim: true },
    fullName: { type: String, required: true, trim: true },
    course: { type: String, trim: true },
    yearLevel: { type: Number, min: 1, max: 6 },
    college: { type: String, trim: true },
    email: { type: String, trim: true, lowercase: true },
    // "Forager Bee" sign-ups: approval makes a learner account; the tutor application flow
    // (Phase 2) picks this up so they don't have to apply twice.
    wantsToTutor: { type: Boolean, default: false },
    username: { type: String, required: true, lowercase: true, trim: true },
    passwordHash: { type: String, required: true, select: false },
    referralCode: { type: String, uppercase: true, trim: true },
    idPhotoPath: { type: String },

    rosterMatches: { type: [rosterMatchSchema], default: [] },
    bestScore: { type: Number, default: 0 },
    // Set when an admin links a roster entry by hand ("Link other entry").
    linkedRoster: { type: Schema.Types.ObjectId, ref: 'RosterStudent' },

    status: { type: String, enum: ['pending', 'approved', 'rejected'], default: 'pending' },
    review: {
      by: { type: Schema.Types.ObjectId, ref: 'User' },
      at: { type: Date },
      note: { type: String, trim: true, maxlength: 1000 },
    },
    user: { type: Schema.Types.ObjectId, ref: 'User' },
    batch: { type: Schema.Types.ObjectId, ref: 'ApprovalBatch' },
  },
  { collection: 'registrations', timestamps: true },
);

// Only one pending sign-up per username and per student ID; rejected ones may sign up again.
registrationSchema.index({ username: 1 }, { unique: true, partialFilterExpression: { status: 'pending' } });
registrationSchema.index({ studentId: 1 }, { unique: true, partialFilterExpression: { status: 'pending' } });
registrationSchema.index({ status: 1, createdAt: -1 });

export type RegistrationDoc = InferSchemaType<typeof registrationSchema> & { _id: Types.ObjectId; createdAt: Date };
export const Registration = model('Registration', registrationSchema);
