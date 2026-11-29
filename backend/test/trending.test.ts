import { afterAll, beforeAll, beforeEach, describe, expect, it } from 'vitest';
import { trendingPhrases, trendingTopics, TrendDoc } from '../src/nlp/trending';
import { POST_TOPICS } from '../src/routes/feed';
import { api, closePool, ensureSchema, registerUser, resetDb, testApp } from './helpers';

const NOW = new Date('2026-11-29T12:00:00Z');
const daysAgo = (d: number) => new Date(NOW.getTime() - d * 24 * 60 * 60 * 1000);
let author = 0;
const doc = (title: string, d: number, topic: string | null = null, engagement = 0): TrendDoc => ({
  title,
  content: '',
  topic,
  createdAt: daysAgo(d),
  engagement,
  authorId: `a${author++}`,
});

describe('trending phrases (Run 156)', () => {
  it('finds what is new this week, not what is always there', () => {
    const docs = [
      doc('Smart India Hackathon team needed', 1),
      doc('Anyone going to Smart India Hackathon?', 2),
      doc('Smart India Hackathon problem statements are out', 3),
      // "interview" is always talked about.
      doc('Backend interview tips', 1),
      doc('Interview prep for product companies', 2),
      ...Array.from({ length: 9 }, (_, i) => doc(`Interview story number ${i}`, 10 + i)),
    ];
    const trends = trendingPhrases(docs, NOW);
    expect(trends[0].text).toMatch(/hackathon|smart india|india hackathon/);
    const interview = trends.find((t) => t.text === 'interview');
    const hackathon = trends.find((t) => t.text.includes('hackathon'))!;
    expect(interview === undefined || interview.score < hackathon.score).toBe(true);
  });

  it('needs two posts, skips generic and blocked words, and prefers the bigram', () => {
    const docs = [
      doc('Placement season stress', 1),
      doc('Placement season tips please', 2),
      doc('lonely phrase', 1),
    ];
    const trends = trendingPhrases(docs, NOW).map((t) => t.text);
    expect(trends).toContain('placement season');
    expect(trends).not.toContain('placement');
    expect(trends).not.toContain('lonely');
    expect(trends).not.toContain('tips');
  });

  it('one story counts once: duplicates, one author, and fragments of the same posts', () => {
    const same = (d: number, who: string): TrendDoc => ({
      title: 'How do we run calm retros that do not turn into blame sessions?',
      content: 'Keep it constructive for the whole team.',
      topic: null,
      createdAt: daysAgo(d),
      engagement: 0,
      authorId: who,
    });
    // Four copies by one person: no trend at all.
    expect(trendingPhrases([same(1, 'x'), same(2, 'x'), same(3, 'x'), same(1, 'x')], NOW)).toEqual([]);
    // Two people, slightly different words: one story, not eight fragments.
    const trends = trendingPhrases(
      [same(1, 'x'), { ...same(2, 'y'), title: 'Calm retros without blame sessions, any tips?' }],
      NOW,
    );
    expect(trends.length).toBeLessThanOrEqual(2);
    expect(trends.map((t) => t.text).join(' ')).toMatch(/retros|blame sessions|calm/);
    expect(trends.map((t) => t.text)).not.toContain('team keep');
  });

  it('ranks topics by this week against the weeks before', () => {
    const docs = [
      doc('a', 1, 'career'), doc('b', 2, 'career'), doc('c', 3, 'career'),
      doc('d', 1, 'academics'),
      doc('e', 10, 'academics'), doc('f', 11, 'academics'), doc('g', 12, 'academics'),
    ];
    const topics = trendingTopics(docs, NOW, POST_TOPICS);
    expect(topics[0]).toMatchObject({ id: 'career', posts: 3 });
    expect(topics[0].change).toBeGreaterThan(topics[1].change);
  });
});

describe('GET /posts/trending', () => {
  beforeAll(ensureSchema);
  beforeEach(resetDb);
  afterAll(closePool);

  it('returns phrases and topics from recent posts', async () => {
    const app = testApp();
    const user = await registerUser(app, 'Tara', 'tara@example.com');
    const other = await registerUser(app, 'Ravi', 'ravi@example.com');
    for (const [who, title, content] of [
      [user, 'Smart India Hackathon team needed', 'We have two developers already'],
      [other, 'Smart India Hackathon ideas wanted', 'Looking for problem statements to pick'],
    ] as const) {
      const res = await api.post(app, '/posts', who.token, { title, content, topic: 'projects' });
      expect(res.status).toBe(201);
    }
    const res = await api.get(app, '/posts/trending', user.token);
    expect(res.status).toBe(200);
    expect(res.body.phrases.map((p: { text: string }) => p.text).join(' ')).toMatch(/hackathon/);
    expect(res.body.topics[0]).toMatchObject({ id: 'projects', posts: 2 });
  });
});

describe('helpful points and top helpers (Run 156)', () => {
  beforeAll(ensureSchema);
  beforeEach(resetDb);
  afterAll(closePool);

  it('counts upvotes and best answers, never your own', async () => {
    const app = testApp();
    const asker = await registerUser(app, 'Asha', 'asha@example.com');
    const helper = await registerUser(app, 'Hari', 'hari@example.com');
    const voter = await registerUser(app, 'Vani', 'vani@example.com');
    const q = await api.post(app, '/posts', asker.token, { title: 'How to learn system design?', content: 'Two months left' });
    const a = await api.post(app, `/posts/${q.body.id}/comments`, helper.token, { content: 'Read real design docs and draw them' });
    expect(a.status).toBe(201);
    await api.post(app, `/posts/${q.body.id}/comments/${a.body.id}/vote`, voter.token, {});
    await api.post(app, `/posts/${q.body.id}/comments/${a.body.id}/vote`, asker.token, {});
    await api.put(app, `/posts/${q.body.id}/best`, asker.token, { comment_id: a.body.id });

    const profile = await api.get(app, `/users/${helper.id}/profile`, voter.token);
    expect(profile.status).toBe(200);
    expect(profile.body).toMatchObject({ helpful_points: 7, best_answers: 1 });

    // Answers carry the answerer's photo slot (Run 158), null without one.
    const list = await api.get(app, `/posts/${q.body.id}/comments`, voter.token);
    expect(list.body.items[0].author).toHaveProperty('avatar_url', null);

    const top = await api.get(app, '/posts/top-helpers', voter.token);
    expect(top.status).toBe(200);
    expect(top.body.items[0]).toMatchObject({ id: helper.id, name: 'Hari', points: 7 });
  });
});
