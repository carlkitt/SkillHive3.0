/** A non-negative whole number: Honey, points, XP and counts are never fractional. */
export const wholeNumber = (defaultValue = 0) => ({
  type: Number,
  default: defaultValue,
  min: 0,
  validate: { validator: Number.isInteger, message: '{PATH} must be a whole number' },
});

export const ROLES = ['learner', 'tutor', 'admin', 'system'] as const;
export type Role = (typeof ROLES)[number];
