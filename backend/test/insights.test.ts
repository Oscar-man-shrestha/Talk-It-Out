import { afterAll, beforeAll, beforeEach, describe, expect, it } from 'vitest';
import { api, closePool, ensureSchema, registerUser, resetDb, testApp, testPool } from './helpers';

beforeAll(ensureSchema);
beforeEach(resetDb);
afterAll(closePool);

async function makePremium(userId: string) {
  await testPool().query(
    `INSERT INTO subscriptions (user_id, provider, status, expires_at) VALUES ($1, 'manual', 'active', NULL)`,
    [userId],
  );
}

async function addEducation(userId: string, field: string) {
  await testPool().query(
    `INSERT INTO user_educations (user_id, school, degree, field_of_study, start_year, end_year)
     VALUES ($1, 'Test University', 'B.Tech', $2, 2022, 2026)`,
    [userId, field],
  );
}

describe('GET /posts/:id/insights (Run 158, API.md 97)', () => {
  it('only the asker sees the numbers; free gets counts, Premium gets more', async () => {
    const app = testApp();
    const asker = await registerUser(app, 'Asker', 'asker@example.com');
    const q = await api.post(app, '/posts', asker.token, { title: 'How do I prepare for GATE?', content: 'Six months left' });
    const readers = [];
    for (let i = 0; i < 6; i++) {
      const r = await registerUser(app, `Reader ${i}`, `reader${i}@example.com`);
      await addEducation(r.id, i < 4 ? 'Computer Science' : 'Mechanical');
      await api.post(app, `/posts/${q.body.id}/signals`, r.token, { kind: 'open' });
      readers.push(r);
    }
    await api.post(app, `/posts/${q.body.id}/signals`, readers[0].token, { kind: 'save' });
    // The asker's own opens never count.
    await api.post(app, `/posts/${q.body.id}/signals`, asker.token, { kind: 'open' });

    const other = await api.get(app, `/posts/${q.body.id}/insights`, readers[1].token);
    expect(other.status).toBe(403);

    const free = await api.get(app, `/posts/${q.body.id}/insights`, asker.token);
    expect(free.status).toBe(200);
    expect(free.body).toMatchObject({ views: 6, saves: 1, likes: 0, answers: 0, premium: false, views_by_day: null, audience: null });

    await makePremium(asker.id);
    const paid = await api.get(app, `/posts/${q.body.id}/insights`, asker.token);
    expect(paid.body.premium).toBe(true);
    expect(paid.body.views_by_day).toHaveLength(7);
    expect(paid.body.views_by_day[6].views).toBe(6);
    // 4 Computer Science readers form a group; 2 others are too few to show.
    expect(paid.body.audience.total).toBe(6);
    expect(paid.body.audience.groups[0]).toMatchObject({ people: 4 });
    expect(paid.body.audience.groups.at(-1)).toEqual({ label: 'Other', people: 2 });
  });

  it('no breakdown with fewer than 5 readers', async () => {
    const app = testApp();
    const asker = await registerUser(app, 'Asker', 'asker@example.com');
    await makePremium(asker.id);
    const q = await api.post(app, '/posts', asker.token, { title: 'Is a laptop with 8 GB enough?', content: 'For college' });
    const r = await registerUser(app, 'Reader', 'reader@example.com');
    await api.post(app, `/posts/${q.body.id}/signals`, r.token, { kind: 'open' });
    const res = await api.get(app, `/posts/${q.body.id}/insights`, asker.token);
    expect(res.body).toMatchObject({ views: 1, premium: true, audience: null });
  });
});
