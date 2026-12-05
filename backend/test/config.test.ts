import { describe, expect, it } from 'vitest';
import { ConfigError, loadConfig } from '../src/config/env.js';
import { baseTestEnv, testConfig } from './helpers/config.js';

describe('loadConfig', () => {
  it('applies the proposal defaults', () => {
    const config = testConfig();
    expect(config.server.port).toBe(4000);
    expect(config.server.adminPort).toBe(4001);
    expect(config.timezone).toBe('Asia/Manila');
    expect(config.business.topup).toMatchObject({ honeyPer100Pesos: 95, minPesos: 20, maxPesos: 5000, stepPesos: 20 });
    expect(config.business.cashout).toMatchObject({ minHoney: 100, centavosPerHoney: 100, saturdayCutoff: '23:59' });
    expect(config.business.bookings).toEqual({ cancelWindowHours: 24, autoCompleteAfterHours: 2 });
    expect(config.business.referralRewardPoints).toBe(0);
    expect(config.business.slotSeatsByLevel).toEqual([
      { fromLevel: 1, maxSeats: 2 },
      { fromLevel: 3, maxSeats: 5 },
      { fromLevel: 5, maxSeats: 10 },
      { fromLevel: 7, maxSeats: 20 },
    ]);
    expect(config.business.videoCallMaxPeople).toBe(10);
  });

  it('reads seats per slot by level, and refuses tiers that make no sense', () => {
    expect(testConfig({ SLOT_SEATS_BY_LEVEL: ' 1:3 , 4:8 ' }).business.slotSeatsByLevel).toEqual([
      { fromLevel: 1, maxSeats: 3 },
      { fromLevel: 4, maxSeats: 8 },
    ]);
    expect(() => testConfig({ SLOT_SEATS_BY_LEVEL: '1-2' })).toThrow(/level:seats/);
    expect(() => testConfig({ SLOT_SEATS_BY_LEVEL: '2:2,4:5' })).toThrow(/start with level 1/);
    expect(() => testConfig({ SLOT_SEATS_BY_LEVEL: '' })).toThrow(/start with level 1/);
    expect(() => testConfig({ SLOT_SEATS_BY_LEVEL: '1:5,3:2' })).toThrow(/seats must not fall/);
    expect(() => testConfig({ SLOT_SEATS_BY_LEVEL: '1:2,3:2,3:5' })).toThrow(/levels must rise/);
    expect(() => testConfig({ SLOT_SEATS_BY_LEVEL: '1:0' })).toThrow(/seats must be 1 to 50/);
    expect(() => testConfig({ SLOT_SEATS_BY_LEVEL: '1:2,5:51' })).toThrow(/seats must be 1 to 50/);
    expect(testConfig({ VIDEO_CALL_MAX_PEOPLE: '6' }).business.videoCallMaxPeople).toBe(6);
    expect(() => testConfig({ VIDEO_CALL_MAX_PEOPLE: '1' })).toThrow(/VIDEO_CALL_MAX_PEOPLE/);
  });

  it('rejects a missing MongoDB URI and a short JWT secret, listing both', () => {
    const run = () => loadConfig({ NODE_ENV: 'test', JWT_ACCESS_SECRET: 'short' });
    expect(run).toThrow(ConfigError);
    expect(run).toThrow(/MONGODB_URI/);
    expect(run).toThrow(/JWT_ACCESS_SECRET/);
  });

  it('requires PayMongo and LiveKit keys in production', () => {
    expect(() => loadConfig({ ...baseTestEnv, NODE_ENV: 'production' })).toThrow(/PAYMONGO_SECRET_KEY/);
    expect(() => loadConfig({ ...baseTestEnv, NODE_ENV: 'production' })).toThrow(/LIVEKIT_API_SECRET/);
  });

  it('takes the three LiveKit settings together, with the wss:// address', () => {
    const livekit = { LIVEKIT_URL: 'wss://skillhive.livekit.cloud', LIVEKIT_API_KEY: 'APIkey', LIVEKIT_API_SECRET: 'secret' };
    expect(testConfig(livekit).livekit).toEqual({ url: 'wss://skillhive.livekit.cloud', apiKey: 'APIkey', apiSecret: 'secret' });
    expect(testConfig().livekit).toEqual({ url: undefined, apiKey: undefined, apiSecret: undefined });
    expect(() => testConfig({ LIVEKIT_URL: livekit.LIVEKIT_URL, LIVEKIT_API_KEY: 'APIkey' })).toThrow(/together/);
    expect(() => testConfig({ ...livekit, LIVEKIT_URL: 'https://skillhive.livekit.cloud' })).toThrow(/wss:\/\//);
  });

  it('rejects top-up settings that would create fractional Honey', () => {
    expect(() => testConfig({ TOPUP_STEP_PESOS: '10' })).toThrow(/multiple of 100/);
    expect(() => testConfig({ TOPUP_MIN_PESOS: '30' })).toThrow(/multiples of TOPUP_STEP_PESOS/);
  });

  it('rejects an unknown time zone and clashing ports', () => {
    expect(() => testConfig({ BUSINESS_TIMEZONE: 'Mars/Olympus' })).toThrow(/time zone/);
    expect(() => testConfig({ ADMIN_PORT: '4000' })).toThrow(/ADMIN_PORT/);
  });

  it('parses CORS origins and trims the public URL', () => {
    const config = testConfig({ CORS_ORIGINS: 'https://a.example, https://b.example', PUBLIC_BASE_URL: 'https://x.ts.net/' });
    expect(config.server.corsOrigins).toEqual(['https://a.example', 'https://b.example']);
    expect(config.server.publicBaseUrl).toBe('https://x.ts.net');
  });
});
