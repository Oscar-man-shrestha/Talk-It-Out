import supertest from 'supertest';
import { afterAll, beforeAll, beforeEach, describe, expect, it } from 'vitest';
import { branchOf, techOf } from '../src/routes/discover';
import { rankForYou, RankPost } from '../src/nlp/rank';
import { api, closePool, ensureSchema, registerUser, resetDb, testApp, testPool } from './helpers';

beforeAll(ensureSchema);
beforeEach(resetDb);
afterAll(closePool);

describe('post labels (API.md 82)', () => {
  it('posts carry a label, default discussion, and both feeds filter by it', async () => {
    const app = testApp();
    const u = await registerUser(app, 'Lab', 'lab@example.com');
    const doubt = await api.post(app, '/posts', u.token, { title: 'Why does my CNN overfit?', content: 'Validation loss rises after epoch 3.', kind: 'doubt' });
    const plain = await api.post(app, '/posts', u.token, { content: 'Hello everyone, glad to be here.' });
    expect(doubt.status).toBe(201);
    expect(doubt.body.kind).toBe('doubt');
    expect(plain.body.kind).toBe('discussion');
    expect((await api.post(app, '/posts', u.token, { content: 'x', kind: 'spam' })).status).toBe(422);

    const only = await api.get(app, '/posts?kind=doubt', u.token);
    expect(only.body.items.map((p: { id: string }) => p.id)).toEqual([doubt.body.id]);
    const forYou = await api.get(app, '/posts?mode=for_you&kind=doubt', u.token);
    expect(forYou.body.items.every((p: { kind: string }) => p.kind === 'doubt')).toBe(true);

    // Questions cannot be edited once posted (Run 160), labels included.
    const patched = await supertest(app)
      .patch(`/posts/${plain.body.id}`)
      .set('Authorization', `Bearer ${u.token}`)
      .send({ kind: 'collab' });
    expect(patched.status).toBe(403);
    expect(patched.body.error.code).toBe('question_locked');
  });
});

describe('interests in your own words (API.md 83)', () => {
  it('are saved, de-duplicated, and lift matching posts in For You', async () => {
    const app = testApp();
    const me = await registerUser(app, 'Me', 'me@example.com');
    const other = await registerUser(app, 'Other', 'other@example.com');
    const put = await api.put(app, '/users/me/interests', me.token, {
      interests: [],
      custom: ['Rust', 'rust', 'GATE prep'],
    });
    expect(put.status).toBe(200);
    expect(put.body.custom).toEqual(['Rust', 'GATE prep']);
    expect((await api.get(app, '/users/me/interests', me.token)).body.custom).toEqual(['Rust', 'GATE prep']);
    // Omitting custom keeps them.
    await api.put(app, '/users/me/interests', me.token, { interests: [] });
    expect((await api.get(app, '/users/me/interests', me.token)).body.custom).toHaveLength(2);

    await api.post(app, '/posts', other.token, { title: 'Best way to learn Rust ownership?', content: 'The borrow checker keeps rejecting my code.' });
    await api.post(app, '/posts', other.token, { title: 'Favourite lunch spots', content: 'Any good places near campus?' });
    const feed = await api.get(app, '/posts?mode=for_you', me.token);
    expect(feed.body.items[0].title).toContain('Rust');
    expect(feed.body.items[0].reason.text).toBe('Because you follow Rust');
  });
});

describe('Premium priority (Run 145)', () => {
  it('lifts a Premium author a little, never above a clearly better match', () => {
    const now = new Date();
    const base = (id: string, premium: boolean): RankPost => ({
      id, title: 'Same question', content: 'identical text about exams', topic: null,
      authorId: id, createdAt: now, likes: 0, comments: 0, inMyGroups: false, engagedByMe: false,
      authorPremium: premium,
    });
    const ranked = rankForYou([base('free', false), base('paid', true)], {
      userId: 'viewer', picked: [], engaged: [], hidden: new Set(), disliked: new Map(), now,
    });
    expect(ranked[0].id).toBe('paid');
    expect(ranked[0].score - ranked[1].score).toBeLessThan(0.1);
  });
});

describe('find people (API.md 84)', () => {
  it('reads branch and technology from text', () => {
    expect(branchOf('Computer Science B.Tech')).toBe('cse');
    expect(branchOf('Artificial Intelligence and Data Science')).toBe('aids');
    expect(branchOf('ECE')).toBe('ece');
    expect(techOf('PyTorch, HTML, scikit-learn')).toEqual(expect.arrayContaining(['dl', 'web', 'ml']));
    expect(techOf('HTML and CSS')).not.toContain('ml'); // "ml" never matches inside "html"
  });

  it('puts the same branch first, filters by tech, and hides blocked people', async () => {
    const app = testApp();
    const me = await registerUser(app, 'Me', 'me2@example.com');
    const cse = await registerUser(app, 'Cara CSE', 'cara@example.com');
    const mech = await registerUser(app, 'Mo Mech', 'mo@example.com');
    const blocked = await registerUser(app, 'Bo Blocked', 'bo@example.com');
    const edu = (token: string, field: string) =>
      api.post(app, '/users/me/educations', token, { school: 'Anna University', degree: 'B.E.', field_of_study: field, start_year: 2021, end_year: 2025 });
    await edu(me.token, 'Computer Science');
    await edu(cse.token, 'Computer Science and Engineering');
    await edu(mech.token, 'Mechanical Engineering');
    await edu(blocked.token, 'Computer Science');
    await api.put(app, '/users/me/profile', mech.token, { skills: ['PyTorch', 'NLP'] });
    await api.put(app, '/users/me/profile', cse.token, { skills: ['React'] });
    await testPool().query('INSERT INTO user_blocks (blocker_id, blocked_id) VALUES ($1, $2)', [me.id, blocked.id]);

    const all = await api.get(app, '/users/discover', me.token);
    expect(all.status).toBe(200);
    expect(all.body.my_branch).toBe('cse');
    expect(all.body.items[0]).toMatchObject({ name: 'Cara CSE', branch: 'cse' });
    expect(all.body.items[0].reason).toContain('Same branch');
    expect(all.body.items.map((p: { name: string }) => p.name)).not.toContain('Bo Blocked');

    const nlp = await api.get(app, '/users/discover?tech=nlp,dl', me.token);
    expect(nlp.body.items.map((p: { name: string }) => p.name)).toEqual(['Mo Mech']);
    const mineOnly = await api.get(app, '/users/discover?branch=mine', me.token);
    expect(mineOnly.body.items.map((p: { name: string }) => p.name)).toEqual(['Cara CSE']);
    const q = await api.get(app, '/users/discover?q=mo', me.token);
    expect(q.body.items.map((p: { name: string }) => p.name)).toContain('Mo Mech');
  });
});

describe('Find people: near me and same college (Run 148)', () => {
  it('ranks people in your city and college higher and can show only them', async () => {
    const { cityOf } = await import('../src/routes/discover');
    expect(cityOf('Bengaluru, Karnataka')).toBe('bangalore');
    expect(cityOf('Bangalore, India')).toBe('bangalore');
    expect(cityOf('')).toBeNull();

    const app = testApp();
    const me = await registerUser(app, 'Me', 'me2@example.com');
    const near = await registerUser(app, 'Near', 'near@example.com');
    const far = await registerUser(app, 'Far', 'far@example.com');
    await api.put(app, '/users/me/profile', me.token, { location: 'Bangalore, India' });
    await api.put(app, '/users/me/profile', near.token, { location: 'Bengaluru' });
    await api.put(app, '/users/me/profile', far.token, { location: 'Pune' });
    const all = await api.get(app, '/users/discover', me.token);
    expect(all.body.my_city).toBe('Bangalore');
    expect(all.body.items[0].name).toBe('Near');
    expect(all.body.items[0].near).toBe(true);
    expect(all.body.items[0].reason).toContain('Near you');
    const only = await api.get(app, '/users/discover?near=1', me.token);
    expect(only.body.items.map((i: { name: string }) => i.name)).toEqual(['Near']);
  });
});
