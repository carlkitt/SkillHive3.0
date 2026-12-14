import { z } from 'zod';

/**
 * Every setting the API needs, read from the environment and checked once at startup.
 * The business numbers from the proposal (rates, minimums, windows) live here too, so they
 * can change without touching code.
 */

const int = (fallback: number) => z.coerce.number().int().nonnegative().default(fallback);
const optionalString = z
  .string()
  .trim()
  .optional()
  .transform((v) => (v ? v : undefined));

/** The most seats any slot can have, whatever the tiers say. */
export const MAX_SEATS_PER_SLOT = 50;

export interface SeatTier {
  fromLevel: number;
  maxSeats: number;
}

/**
 * "1:2,3:5,5:10,7:20" → from level 1, 2 seats; from level 3, 5 seats; and so on.
 * Must start at level 1, with levels rising and seats never falling.
 */
function seatTiers(fallback: string) {
  return z
    .string()
    .default(fallback)
    .transform((value, ctx): SeatTier[] => {
      const tiers: SeatTier[] = [];
      for (const part of value.split(',').map((p) => p.trim()).filter(Boolean)) {
        const match = /^(\d+):(\d+)$/.exec(part);
        if (!match) {
          ctx.addIssue({ code: 'custom', message: `"${part}" should look like level:seats, e.g. 3:5` });
          return z.NEVER;
        }
        tiers.push({ fromLevel: Number(match[1]), maxSeats: Number(match[2]) });
      }
      const problem =
        tiers.length === 0 || tiers[0]!.fromLevel !== 1
          ? 'must start with level 1, e.g. 1:2,3:5'
          : tiers.some((t, i) => i > 0 && (t.fromLevel <= tiers[i - 1]!.fromLevel || t.maxSeats < tiers[i - 1]!.maxSeats))
            ? 'levels must rise and seats must not fall'
            : tiers.some((t) => t.maxSeats < 1 || t.maxSeats > MAX_SEATS_PER_SLOT)
              ? `seats must be 1 to ${MAX_SEATS_PER_SLOT}`
              : null;
      if (problem) {
        ctx.addIssue({ code: 'custom', message: `SLOT_SEATS_BY_LEVEL ${problem}` });
        return z.NEVER;
      }
      return tiers;
    });
}

/**
 * "0,150,300,600,…" → the total XP needed to reach level 1, 2, 3, … Must start at 0 and rise.
 * The defaults match the proposal's "Level 3, 340 / 600 XP".
 */
function levelThresholds(fallback: string) {
  return z
    .string()
    .default(fallback)
    .transform((value, ctx): number[] => {
      const parts = value.split(',').map((p) => p.trim()).filter(Boolean);
      const xp = parts.map(Number);
      const problem = parts.some((p) => !/^\d+$/.test(p))
        ? 'must be whole numbers separated by commas, e.g. 0,150,300'
        : xp.length < 2 || xp[0] !== 0
          ? 'must start with 0 (level 1) and list at least two levels'
          : xp.some((n, i) => i > 0 && n <= xp[i - 1]!)
            ? 'must rise from one level to the next'
            : null;
      if (problem) {
        ctx.addIssue({ code: 'custom', message: `LEVEL_XP ${problem}` });
        return z.NEVER;
      }
      return xp;
    });
}

const envSchema = z
  .object({
    NODE_ENV: z.enum(['development', 'test', 'production']).default('development'),
    LOG_LEVEL: z.enum(['fatal', 'error', 'warn', 'info', 'debug', 'trace', 'silent']).default('info'),

    HOST: z.string().default('127.0.0.1'),
    PORT: z.coerce.number().int().min(1).max(65535).default(4000),
    ADMIN_PORT: z.coerce.number().int().min(1).max(65535).default(4001),
    PUBLIC_BASE_URL: z.url().default('http://localhost:4000'),
    CORS_ORIGINS: optionalString,

    MONGODB_URI: z.string().min(1, 'MONGODB_URI is required'),
    JWT_ACCESS_SECRET: z.string().min(32, 'JWT_ACCESS_SECRET must be at least 32 characters'),
    ACCESS_TOKEN_TTL_MINUTES: z.coerce.number().int().min(1).max(60).default(15),
    REFRESH_TOKEN_TTL_DAYS: z.coerce.number().int().min(1).max(90).default(30),
    BCRYPT_ROUNDS: z.coerce.number().int().min(4).max(15).default(12),

    // Abuse limits, per client IP (and per username for login).
    RATE_LIMIT_LOGIN_PER_15_MIN: z.coerce.number().int().min(1).default(10),
    RATE_LIMIT_AUTH_PER_15_MIN: z.coerce.number().int().min(1).default(60),
    RATE_LIMIT_API_PER_MIN: z.coerce.number().int().min(1).default(300),
    RATE_LIMIT_SOCIAL_PER_MIN: z.coerce.number().int().min(1).default(60),

    UPLOADS_DIR: z.string().default('./uploads'),
    // App builds offered to installed apps (Windows installer, Android APK): see modules/updates.
    RELEASES_DIR: z.string().default('./releases'),
    BUSINESS_TIMEZONE: z.string().default('Asia/Manila'),

    PAYMONGO_SECRET_KEY: optionalString,
    PAYMONGO_WEBHOOK_SECRET: optionalString,

    LIVEKIT_URL: optionalString,
    LIVEKIT_API_KEY: optionalString,
    LIVEKIT_API_SECRET: optionalString,

    // Business settings (proposal page 28 + decisions in docs/BUILD_PLAN.md §2)
    TOPUP_HONEY_PER_100_PESOS: int(95),
    TOPUP_MIN_PESOS: int(20),
    TOPUP_MAX_PESOS: int(5000),
    TOPUP_STEP_PESOS: int(20),
    TOPUP_EXPIRY_MINUTES: int(30),
    CASHOUT_MIN_HONEY: int(100),
    CASHOUT_CENTAVOS_PER_HONEY: int(100),
    CASHOUT_CUTOFF_SATURDAY: z
      .string()
      .regex(/^([01]\d|2[0-3]):[0-5]\d$/, 'CASHOUT_CUTOFF_SATURDAY must be HH:mm')
      .default('23:59'),
    CANCEL_WINDOW_HOURS: int(24),
    AUTO_COMPLETE_AFTER_HOURS: int(2),
    REFERRAL_REWARD_POINTS: int(0),
    ROSTER_STRONG_MATCH_SCORE: int(85),
    // Seats a tutor may open per slot, by tutor level: "fromLevel:maxSeats,...".
    SLOT_SEATS_BY_LEVEL: seatTiers('1:2,3:5,5:10,7:20'),
    // People one video call may hold, the tutor included; online slots get one seat fewer.
    // Face-to-face classes aren't limited by this, only by the tutor's level.
    VIDEO_CALL_MAX_PEOPLE: z.coerce.number().int().min(2).max(MAX_SEATS_PER_SLOT + 1).default(10),
    // Total XP for level 1, 2, 3, …; XP comes from missions and completed sessions.
    LEVEL_XP: levelThresholds('0,150,300,600,1000,1500,2100,2800,3600,4500'),
    XP_PER_SESSION_LEARNED: int(20),
    XP_PER_SESSION_TAUGHT: int(30),
  })
  .superRefine((env, ctx) => {
    if (!isValidTimeZone(env.BUSINESS_TIMEZONE)) {
      ctx.addIssue({ code: 'custom', path: ['BUSINESS_TIMEZONE'], message: 'Unknown time zone' });
    }
    if (env.PORT === env.ADMIN_PORT) {
      ctx.addIssue({ code: 'custom', path: ['ADMIN_PORT'], message: 'ADMIN_PORT must differ from PORT' });
    }
    // Honey must always be a whole number: every allowed top-up amount must convert exactly.
    if (env.TOPUP_STEP_PESOS === 0 || (env.TOPUP_STEP_PESOS * env.TOPUP_HONEY_PER_100_PESOS) % 100 !== 0) {
      ctx.addIssue({
        code: 'custom',
        path: ['TOPUP_STEP_PESOS'],
        message: 'TOPUP_STEP_PESOS × TOPUP_HONEY_PER_100_PESOS must be a multiple of 100',
      });
    } else if (env.TOPUP_MIN_PESOS % env.TOPUP_STEP_PESOS !== 0 || env.TOPUP_MAX_PESOS % env.TOPUP_STEP_PESOS !== 0) {
      ctx.addIssue({
        code: 'custom',
        path: ['TOPUP_MIN_PESOS'],
        message: 'TOPUP_MIN_PESOS and TOPUP_MAX_PESOS must be multiples of TOPUP_STEP_PESOS',
      });
    }
    const livekit = [env.LIVEKIT_URL, env.LIVEKIT_API_KEY, env.LIVEKIT_API_SECRET].filter(Boolean).length;
    if (livekit > 0 && livekit < 3) {
      ctx.addIssue({ code: 'custom', path: ['LIVEKIT_URL'], message: 'Set LIVEKIT_URL, LIVEKIT_API_KEY and LIVEKIT_API_SECRET together' });
    }
    if (env.LIVEKIT_URL && !/^wss?:\/\/[^/\s]+/i.test(env.LIVEKIT_URL)) {
      ctx.addIssue({ code: 'custom', path: ['LIVEKIT_URL'], message: 'LIVEKIT_URL must be the wss:// address, e.g. wss://your-project.livekit.cloud' });
    }
    if (env.TOPUP_MIN_PESOS > env.TOPUP_MAX_PESOS) {
      ctx.addIssue({ code: 'custom', path: ['TOPUP_MAX_PESOS'], message: 'TOPUP_MAX_PESOS is below TOPUP_MIN_PESOS' });
    }
    if (env.NODE_ENV === 'production') {
      const required = [
        'PAYMONGO_SECRET_KEY',
        'PAYMONGO_WEBHOOK_SECRET',
        'LIVEKIT_URL',
        'LIVEKIT_API_KEY',
        'LIVEKIT_API_SECRET',
      ] as const;
      for (const key of required) {
        if (!env[key]) ctx.addIssue({ code: 'custom', path: [key], message: `${key} is required in production` });
      }
    }
  });

function isValidTimeZone(timeZone: string): boolean {
  try {
    new Intl.DateTimeFormat('en-US', { timeZone });
    return true;
  } catch {
    return false;
  }
}

export class ConfigError extends Error {
  override name = 'ConfigError';
}

export type Config = ReturnType<typeof toConfig>;

function toConfig(env: z.infer<typeof envSchema>) {
  return {
    env: env.NODE_ENV,
    isProduction: env.NODE_ENV === 'production',
    logLevel: env.LOG_LEVEL,
    server: {
      host: env.HOST,
      port: env.PORT,
      adminPort: env.ADMIN_PORT,
      publicBaseUrl: env.PUBLIC_BASE_URL.replace(/\/+$/, ''),
      corsOrigins: env.CORS_ORIGINS?.split(',').map((o) => o.trim()).filter(Boolean) ?? [],
    },
    mongo: { uri: env.MONGODB_URI },
    auth: {
      accessSecret: env.JWT_ACCESS_SECRET,
      accessTtlMinutes: env.ACCESS_TOKEN_TTL_MINUTES,
      refreshTtlDays: env.REFRESH_TOKEN_TTL_DAYS,
      bcryptRounds: env.BCRYPT_ROUNDS,
    },
    rateLimits: {
      loginPer15Min: env.RATE_LIMIT_LOGIN_PER_15_MIN,
      authPer15Min: env.RATE_LIMIT_AUTH_PER_15_MIN,
      apiPerMin: env.RATE_LIMIT_API_PER_MIN,
      socialPerMin: env.RATE_LIMIT_SOCIAL_PER_MIN,
    },
    uploadsDir: env.UPLOADS_DIR,
    releasesDir: env.RELEASES_DIR,
    timezone: env.BUSINESS_TIMEZONE,
    paymongo: { secretKey: env.PAYMONGO_SECRET_KEY, webhookSecret: env.PAYMONGO_WEBHOOK_SECRET },
    livekit: { url: env.LIVEKIT_URL, apiKey: env.LIVEKIT_API_KEY, apiSecret: env.LIVEKIT_API_SECRET },
    business: {
      topup: {
        honeyPer100Pesos: env.TOPUP_HONEY_PER_100_PESOS,
        minPesos: env.TOPUP_MIN_PESOS,
        maxPesos: env.TOPUP_MAX_PESOS,
        stepPesos: env.TOPUP_STEP_PESOS,
        expiryMinutes: env.TOPUP_EXPIRY_MINUTES,
      },
      cashout: {
        minHoney: env.CASHOUT_MIN_HONEY,
        centavosPerHoney: env.CASHOUT_CENTAVOS_PER_HONEY,
        saturdayCutoff: env.CASHOUT_CUTOFF_SATURDAY,
      },
      bookings: {
        cancelWindowHours: env.CANCEL_WINDOW_HOURS,
        autoCompleteAfterHours: env.AUTO_COMPLETE_AFTER_HOURS,
      },
      referralRewardPoints: env.REFERRAL_REWARD_POINTS,
      rosterStrongMatchScore: env.ROSTER_STRONG_MATCH_SCORE,
      slotSeatsByLevel: env.SLOT_SEATS_BY_LEVEL,
      videoCallMaxPeople: env.VIDEO_CALL_MAX_PEOPLE,
      levelXp: env.LEVEL_XP,
      xpPerSessionLearned: env.XP_PER_SESSION_LEARNED,
      xpPerSessionTaught: env.XP_PER_SESSION_TAUGHT,
    },
  } as const;
}

/** Reads and validates settings. Throws a ConfigError listing every problem at once. */
export function loadConfig(source: NodeJS.ProcessEnv = process.env): Config {
  const parsed = envSchema.safeParse(source);
  if (!parsed.success) {
    throw new ConfigError(`Invalid configuration:\n${z.prettifyError(parsed.error)}`);
  }
  return toConfig(parsed.data);
}
