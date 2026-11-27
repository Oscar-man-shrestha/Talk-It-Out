import supertest from 'supertest';
import { afterAll, beforeAll, beforeEach, describe, expect, it } from 'vitest';
import { runMemberPremiumSweep } from '../src/routes/memberPremium';
import { api, closePool, ensureSchema, resetDb, seedGroup, testApp, testPool } from './helpers';

beforeAll(ensureSchema);
beforeEach(resetDb);
afterAll(closePool);

const KEY = 'member-premium-key';
const withKey = { 'X-Pipeline-Key': KEY, 'Content-Type': 'application/json' };

async function grantPremium(userId: string) {
  await testPool().query(
    `INSERT INTO subscriptions (user_id, provider, status, expires_at) VALUES ($1, 'manual', 'active', NULL)`,
    [userId],
  );
}

const inMinutes = (m: number) => new Date(Date.now() + m * 60_000).toISOString();

describe('writing coach (API.md 77)', () => {
  it('Premium previews a named draft in a chosen tone, and the worker gets that tone', async () => {
    const app = testApp({ pipelineApiKey: KEY, runStubWorker: false });
    const { contributor, groupId } = await seedGroup(app);
    const base = `/groups/${groupId}/messages/preview`;

    const free = await api.post(app, base, contributor.token, { text: 'the rota is unfair', tone: 'direct' });
    expect(free.status).toBe(402);
    expect(free.body.error.code).toBe('premium_required');

    await grantPremium(contributor.id);
    const tones = ['direct', 'empathetic'];
    for (const tone of tones) {
      const res = await api.post(app, base, contributor.token, { text: `the rota is unfair ${tone}`, tone });
      expect(res.status).toBe(202);
      expect(res.body.tone).toBe(tone);
    }
    const claim = await supertest(app).post('/internal/pipeline/claim').set(withKey).send('{"max_jobs":5}');
    const byText = Object.fromEntries(
      (claim.body.jobs as { text: string; tone: string }[]).map((j) => [j.text, j.tone]),
    );
    expect(byText['the rota is unfair direct']).toBe('direct');
    expect(byText['the rota is unfair empathetic']).toBe('empathetic');
  });

  it('never lets an anonymous draft carry a chosen tone', async () => {
    const app = testApp({ pipelineApiKey: KEY, runStubWorker: false });
    const { contributor, groupId } = await seedGroup(app);
    await grantPremium(contributor.id);
    const base = `/groups/${groupId}/messages/preview`;
    const anon = await api.post(app, base, contributor.token, {
      text: 'anonymous draft',
      is_anonymous: true,
      tone: 'socratic',
    });
    expect(anon.status).toBe(422);
    expect(anon.body.error.code).toBe('tone_anonymous');

    // A named toned preview sent anonymously drops the tone and is rewritten again.
    const named = await api.post(app, base, contributor.token, { text: 'switching to anonymous', tone: 'socratic' });
    await testPool().query(
      `UPDATE raw_messages SET pipeline_status = 'done', rewritten_text = 'toned' WHERE id = $1`,
      [named.body.id],
    );
    const sent = await api.post(app, `${base}/${named.body.id}/send`, contributor.token, { is_anonymous: true });
    expect(sent.status).toBe(201);
    const { rows } = await testPool().query(
      'SELECT preview_tone, pipeline_status, rewritten_text, is_anonymous FROM raw_messages WHERE id = $1',
      [named.body.id],
    );
    expect(rows[0]).toMatchObject({ preview_tone: null, pipeline_status: 'queued', rewritten_text: null, is_anonymous: true });
  });
});

describe('digest and your voice (API.md 78)', () => {
  it('are Premium, summarise your groups, and count only your own messages', async () => {
    const app = testApp();
    const { controller, contributor, groupId } = await seedGroup(app);
    expect((await api.get(app, '/me/digest', contributor.token)).status).toBe(402);
    expect((await api.get(app, '/me/stats', contributor.token)).status).toBe(402);

    await grantPremium(contributor.id);
    await grantPremium(controller.id);
    await api.post(app, `/groups/${groupId}/messages`, contributor.token, {
      text: 'We should move the deadline to Friday so testing has time.',
      is_anonymous: false,
    });
    await testPool().query(
      `INSERT INTO published_messages (group_id, author_id, text, is_anonymous)
       VALUES ($1, NULL, 'Can we agree the deadline is Friday? Testing needs two more days.', true)`,
      [groupId],
    );

    const digest = await api.get(app, '/me/digest', contributor.token);
    expect(digest.status).toBe(200);
    expect(digest.body.total_new_messages).toBe(1);
    expect(digest.body.my_messages.pending).toBe(1);
    expect(digest.body.groups[0]).toMatchObject({ group_id: groupId, new_messages: 1, waiting_for_review: null });
    // Never names a sender.
    expect(JSON.stringify(digest.body)).not.toContain('Connie');

    const lead = await api.get(app, '/me/digest', controller.token);
    expect(lead.body.groups[0].waiting_for_review).toBe(1);
    expect(lead.body.to_review).toBe(1);

    const stats = await api.get(app, '/me/stats', contributor.token);
    expect(stats.status).toBe(200);
    expect(stats.body).toMatchObject({ sent: 1, pending: 1, anonymous: 0, acceptance_rate: null });
    expect(stats.body.weeks).toHaveLength(8);
    expect(stats.body.weeks[7].sent).toBe(1);
    const leadStats = await api.get(app, '/me/stats', controller.token);
    expect(leadStats.body.sent).toBe(0);
  });
});

describe('schedule send and reminders (API.md 79-80)', () => {
  it('sends a scheduled message as a normal pending message when due', async () => {
    const app = testApp();
    const { controller, contributor, groupId } = await seedGroup(app);
    const path = `/groups/${groupId}/messages/scheduled`;
    expect((await api.post(app, path, contributor.token, { text: 'later', send_at: inMinutes(60) })).status).toBe(402);
    await grantPremium(contributor.id);
    await grantPremium(controller.id);
    expect((await api.post(app, path, controller.token, { text: 'x', send_at: inMinutes(60) })).status).toBe(403);
    expect((await api.post(app, path, contributor.token, { text: 'past', send_at: inMinutes(-5) })).status).toBe(422);

    const made = await api.post(app, path, contributor.token, {
      text: 'Reminder: retro notes are due tomorrow.',
      is_anonymous: true,
      send_at: inMinutes(60),
    });
    expect(made.status).toBe(201);
    expect((await api.get(app, '/me/scheduled', contributor.token)).body.items).toHaveLength(1);

    // Not due yet: nothing happens.
    expect((await runMemberPremiumSweep(testPool())).sent).toBe(0);
    await testPool().query(`UPDATE scheduled_messages SET send_at = now() - interval '1 second'`);
    expect((await runMemberPremiumSweep(testPool())).sent).toBe(1);

    const { rows } = await testPool().query(
      `SELECT status, is_anonymous, is_preview FROM raw_messages WHERE original_text = 'Reminder: retro notes are due tomorrow.'`,
    );
    expect(rows[0]).toMatchObject({ status: 'pending', is_anonymous: true, is_preview: false });
    const published = await testPool().query('SELECT count(*)::int AS n FROM published_messages');
    expect(published.rows[0].n).toBe(0);
    expect((await api.get(app, '/me/scheduled', contributor.token)).body.items).toHaveLength(0);

    // Cancel works on scheduled ones only.
    const other = await api.post(app, path, contributor.token, { text: 'cancel me', send_at: inMinutes(30) });
    expect((await api.del(app, `/me/scheduled/${other.body.id}`, contributor.token)).status).toBe(204);
    expect((await api.del(app, `/me/scheduled/${other.body.id}`, contributor.token)).status).toBe(404);
  });

  it('fires a reminder notification for a published message, once', async () => {
    const app = testApp();
    const { contributor, groupId } = await seedGroup(app);
    const { rows } = await testPool().query(
      `INSERT INTO published_messages (group_id, author_id, text, is_anonymous)
       VALUES ($1, NULL, 'The demo moves to Thursday.', true) RETURNING id`,
      [groupId],
    );
    const path = `/groups/${groupId}/messages/${rows[0].id}/remind`;
    expect((await api.post(app, path, contributor.token, { remind_at: inMinutes(60) })).status).toBe(402);
    await grantPremium(contributor.id);
    const made = await api.post(app, path, contributor.token, { remind_at: inMinutes(60) });
    expect(made.status).toBe(201);
    const list = await api.get(app, '/me/reminders', contributor.token);
    expect(list.body.items[0]).toMatchObject({ message_id: rows[0].id, text: 'The demo moves to Thursday.' });

    await testPool().query(`UPDATE reminders SET remind_at = now() - interval '1 second'`);
    expect((await runMemberPremiumSweep(testPool())).reminded).toBe(1);
    expect((await runMemberPremiumSweep(testPool())).reminded).toBe(0);
    const notes = await api.get(app, '/notifications', contributor.token);
    expect(notes.body.items.some((n: { type: string }) => n.type === 'reminder')).toBe(true);
  });
});
