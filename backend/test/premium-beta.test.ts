import { afterAll, beforeAll, beforeEach, describe, expect, it } from 'vitest';
import { api, closePool, ensureSchema, registerUser, resetDb, testApp, testPool } from './helpers';

beforeAll(ensureSchema);
beforeEach(resetDb);
afterAll(closePool);

const DAY = 24 * 60 * 60 * 1000;

describe('free beta Premium (API.md 76)', () => {
  it('turns Premium on for the set days, once per account, without payment', async () => {
    const app = testApp({ premiumBetaDays: 30 });
    const user = await registerUser(app, 'Bea', 'bea@example.com');

    const before = await api.get(app, '/billing/beta', user.token);
    expect(before.body).toEqual({ available: true, days: 30, used: false });
    expect((await api.get(app, '/billing/entitlements', user.token)).body.premium).toBe(false);

    const started = await api.post(app, '/billing/beta', user.token);
    expect(started.status).toBe(201);
    expect(started.body).toMatchObject({ premium: true, provider: 'beta', will_renew: false });
    const ends = new Date(started.body.expires_at).getTime();
    expect(Math.abs(ends - (Date.now() + 30 * DAY))).toBeLessThan(60_000);

    expect((await api.get(app, '/billing/entitlements', user.token)).body.premium).toBe(true);
    expect((await api.get(app, '/billing/beta', user.token)).body).toEqual({
      available: false,
      days: 30,
      used: true,
    });

    // Once per account, even after it ends.
    await testPool().query(`UPDATE subscriptions SET expires_at = now() - interval '1 day' WHERE provider = 'beta'`);
    expect((await api.get(app, '/billing/entitlements', user.token)).body.premium).toBe(false);
    const again = await api.post(app, '/billing/beta', user.token);
    expect(again.status).toBe(409);
    expect(again.body.error.code).toBe('beta_used');
  });

  it('is refused when it is off, or when the account already has Premium', async () => {
    const off = testApp({ premiumBetaDays: 0 });
    const a = await registerUser(off, 'Off', 'off@example.com');
    expect((await api.get(off, '/billing/beta', a.token)).body.available).toBe(false);
    const refused = await api.post(off, '/billing/beta', a.token);
    expect(refused.status).toBe(503);
    expect(refused.body.error.code).toBe('beta_off');

    const on = testApp({ premiumBetaDays: 14 });
    const paid = await registerUser(on, 'Paid', 'paid@example.com');
    await testPool().query(
      `INSERT INTO subscriptions (user_id, provider, status, expires_at)
       VALUES ($1, 'manual', 'active', NULL)`,
      [paid.id],
    );
    const dup = await api.post(on, '/billing/beta', paid.token);
    expect(dup.status).toBe(409);
    expect(dup.body.error.code).toBe('already_premium');
  });

  it('needs a signed-in user', async () => {
    const app = testApp({ premiumBetaDays: 30 });
    expect((await api.post(app, '/billing/beta', '')).status).toBe(401);
  });
});
