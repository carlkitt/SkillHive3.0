import { model, Schema, type InferSchemaType, type Types } from 'mongoose';

/** The school roster used to verify sign-ups (v1 enrolled_students + official_students). */
const rosterStudentSchema = new Schema(
  {
    // Stored normalised: upper-case, no spaces or dashes.
    studentId: { type: String, required: true, trim: true },
    fullName: { type: String, required: true, trim: true },
    nameTokens: { type: [String], default: [] },
    course: { type: String, trim: true },
    yearLevel: { type: Number, min: 1, max: 6 },
    college: { type: String, trim: true },
    section: { type: String, trim: true },
    active: { type: Boolean, default: true },
  },
  { collection: 'rosterStudents', timestamps: true },
);

rosterStudentSchema.index({ studentId: 1 }, { unique: true });
rosterStudentSchema.index({ nameTokens: 1 });

export type RosterStudentDoc = InferSchemaType<typeof rosterStudentSchema> & { _id: Types.ObjectId };
export const RosterStudent = model('RosterStudent', rosterStudentSchema);
