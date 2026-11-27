import { afterAll, beforeAll, beforeEach, describe, expect, it } from 'vitest';
import {
  api,
  closePool,
  ensureSchema,
  registerUser,
  resetDb,
  seedGroup,
  testApp,
  testPool,
} from './helpers';

beforeAll(ensureSchema);
beforeEach(resetDb);
afterAll(closePool);

async function grantPremium(userId: string) {
  await testPool().query(
    `INSERT INTO subscriptions (user_id, provider, status, expires_at) VALUES ($1, 'manual', 'active', NULL)`,
    [userId],
  );
}

describe('safety gate on posts and comments (API.md 85)', () => {
  it('refuses hate speech with a strike, then suspends and bans', async () => {
    const app = testApp();
    const u = await registerUser(app, 'Hater', 'hater@example.com');
    const hate = { title: 'About people', content: 'All muslims are terrorists' };

    const first = await api.post(app, '/posts', u.token, hate);
    expect(first.status).toBe(422);
    expect(first.body.error.code).toBe('content_blocked');
    expect(first.body.error.message).toContain('suspended for 24 hours');

    // Suspended: everything is refused until the time is up.
    const blocked = await api.get(app, '/posts', u.token);
    expect(blocked.status).toBe(403);
    expect(blocked.body.error.code).toBe('account_suspended');

    // Two more serious strikes ban the account.
    await testPool().query(
      `INSERT INTO user_strikes (user_id, category, source) VALUES ($1, 'threat', 'post'), ($1, 'scam', 'post')`,
      [u.id],
    );
    await testPool().query('UPDATE users SET suspended_until = NULL WHERE id = $1', [u.id]);
    const again = await api.post(app, '/posts', u.token, { content: 'Weed available, DM me' });
    expect(again.status).toBe(422);
    const login = await api.post(app, '/auth/login', undefined, {
      email: 'hater@example.com',
      password: 'secret123',
    });
    expect(login.status).toBe(403);
    expect(login.body.error.code).toBe('account_banned');
    // Strikes record only the category, never the text.
    const { rows } = await testPool().query('SELECT * FROM user_strikes WHERE user_id = $1', [u.id]);
    expect(Object.keys(rows[0]).sort()).toEqual(['category', 'created_at', 'id', 'source', 'user_id']);
  });

  it('refuses bad words without a strike, and allows ordinary posts', async () => {
    const app = testApp();
    const u = await registerUser(app, 'Swearer', 'swearer@example.com');
    const bad = await api.post(app, '/posts', u.token, { content: 'this shit is broken' });
    expect(bad.status).toBe(422);
    const { rows } = await testPool().query('SELECT count(*)::int AS n FROM user_strikes WHERE user_id = $1', [u.id]);
    expect(rows[0].n).toBe(0);
    const ok = await api.post(app, '/posts', u.token, {
      title: 'Why is my Flutter build failing with this error?',
      content: 'Please help, stuck since morning',
    });
    expect(ok.status).toBe(201);
    expect(ok.body.kind).toBe('help');
  });

  it('the same post twice is spam', async () => {
    const app = testApp();
    const u = await registerUser(app, 'Dup', 'dup@example.com');
    expect((await api.post(app, '/posts', u.token, { content: 'Anyone up for a hackathon team?' })).status).toBe(201);
    const twice = await api.post(app, '/posts', u.token, { content: 'Anyone up for a hackathon team?' });
    expect(twice.status).toBe(422);
  });

  it('assist suggests a label, topic and safety verdict without storing anything', async () => {
    const app = testApp();
    const u = await registerUser(app, 'Asker', 'asker@example.com');
    const res = await api.post(app, '/posts/assist', u.token, {
      title: 'Best course for deep learning?',
      content: 'I know some PyTorch already',
    });
    expect(res.status).toBe(200);
    expect(res.body.kind).toBe('doubt');
    expect(res.body.topic).toBe('ai_ml');
    expect(res.body.blocked).toBeNull();
    const posts = await testPool().query('SELECT count(*)::int AS n FROM posts');
    expect(posts.rows[0].n).toBe(0);
  });

  it('an own topic is stored with topic "other"', async () => {
    const app = testApp();
    const u = await registerUser(app, 'Topic', 'topic@example.com');
    const missing = await api.post(app, '/posts', u.token, { content: 'Robots!', topic: 'other' });
    expect(missing.status).toBe(422);
    const ok = await api.post(app, '/posts', u.token, {
      content: 'Who is building a line follower?',
      topic: 'other',
      topic_label: 'Robotics',
      kind: 'collab',
    });
    expect(ok.status).toBe(201);
    expect(ok.body.topic_label).toBe('Robotics');
  });

  it('group messages keep rude words for the rewrite but refuse scams', async () => {
    const app = testApp({ runStubWorker: false });
    const { contributor, groupId } = await seedGroup(app);
    const rude = await api.post(app, `/groups/${groupId}/messages`, contributor.token, {
      text: 'this shit is broken again',
      is_anonymous: true,
    });
    expect(rude.status).toBe(201);
    const scam = await api.post(app, `/groups/${groupId}/messages`, contributor.token, {
      text: 'Share your OTP with me to claim the prize',
      is_anonymous: true,
    });
    expect(scam.status).toBe(422);
  });
});

describe('author photo on posts (API.md 85)', () => {
  it('links to /media, not under the feed path', async () => {
    const app = testApp();
    const u = await registerUser(app, 'Photo', 'photo@example.com');
    const media = await testPool().query(
      `INSERT INTO media (owner_id, kind, content_type, bytes, byte_size)
       VALUES ($1, 'avatar', 'image/png', '\\x89504e47', 4) RETURNING id`,
      [u.id],
    );
    await testPool().query(
      `INSERT INTO user_profiles (user_id, avatar_media_id) VALUES ($1, $2)
       ON CONFLICT (user_id) DO UPDATE SET avatar_media_id = EXCLUDED.avatar_media_id`,
      [u.id, media.rows[0].id],
    );
    await api.post(app, '/posts', u.token, { content: 'Hello there, any tips for GATE?' });
    const list = await api.get(app, '/posts', u.token);
    const url = list.body.items[0].author.avatar_url as string;
    expect(url).toMatch(/\/media\//);
    expect(url).not.toMatch(/\/posts\/media/);
  });
});

describe('reports (API.md 86)', () => {
  it('reports an account; five reports give it a strike', async () => {
    const app = testApp();
    const target = await registerUser(app, 'Target', 'target@example.com');
    const self = await api.post(app, `/users/${target.id}/report`, target.token, { reason: 'spam' });
    expect(self.status).toBe(422);
    for (let i = 0; i < 5; i++) {
      const r = await registerUser(app, `Reporter ${i}`, `rep${i}@example.com`);
      expect((await api.post(app, `/users/${target.id}/report`, r.token, { reason: 'spam' })).status).toBe(204);
    }
    const { rows } = await testPool().query(
      `SELECT category FROM user_strikes WHERE user_id = $1`,
      [target.id],
    );
    expect(rows.map((r) => r.category)).toEqual(['reported']);
  });

  it('a comment report keeps its reason', async () => {
    const app = testApp();
    const a = await registerUser(app, 'Author', 'author@example.com');
    const b = await registerUser(app, 'Other', 'other@example.com');
    const post = await api.post(app, '/posts', a.token, { content: 'What is a monad?' });
    const c = await api.post(app, `/posts/${post.body.id}/comments`, b.token, { content: 'A burrito.' });
    const r = await api.post(app, `/posts/${post.body.id}/comments/${c.body.id}/report`, a.token, {
      reason: 'misinformation',
    });
    expect(r.status).toBe(204);
    const { rows } = await testPool().query('SELECT reason FROM comment_reports');
    expect(rows[0].reason).toBe('misinformation');
  });
});

describe('accept all (API.md 87)', () => {
  it('publishes every ready rewrite and leaves the rest', async () => {
    const app = testApp({ runStubWorker: false });
    const { controller, contributor, groupId } = await seedGroup(app);
    const ids: string[] = [];
    for (const text of ['first point', 'second point', 'third point']) {
      const r = await api.post(app, `/groups/${groupId}/messages`, contributor.token, { text, is_anonymous: true });
      ids.push(r.body.id);
    }
    await testPool().query(
      `UPDATE raw_messages SET pipeline_status = 'done', rewritten_text = 'A calm rewrite.' WHERE id = ANY($1)`,
      [ids.slice(0, 2)],
    );
    expect((await api.post(app, '/messages/accept-all', contributor.token, { group_id: groupId })).status).toBe(403);
    const res = await api.post(app, '/messages/accept-all', controller.token, { group_id: groupId });
    expect(res.status).toBe(200);
    expect(res.body).toEqual({ accepted: 2, still_pending: 1 });
    const pub = await testPool().query(
      'SELECT author_id, is_anonymous FROM published_messages WHERE group_id = $1',
      [groupId],
    );
    expect(pub.rows).toHaveLength(2);
    // Anonymous stays anonymous.
    expect(pub.rows.every((r) => r.author_id === null && r.is_anonymous)).toBe(true);
  });
});

describe('Premium extras (API.md 88-90)', () => {
  it('profile views: count for everyone, names with Premium', async () => {
    const app = testApp();
    const me = await registerUser(app, 'Me', 'me@example.com');
    const viewer = await registerUser(app, 'Viewer', 'viewer@example.com');
    await api.get(app, `/users/${me.id}/profile`, viewer.token);
    const free = await api.get(app, '/users/me/profile-views', me.token);
    expect(free.body).toMatchObject({ count: 1, locked: true, viewers: [] });
    await grantPremium(me.id);
    const paid = await api.get(app, '/users/me/profile-views', me.token);
    expect(paid.body.locked).toBe(false);
    expect(paid.body.viewers[0].name).toBe('Viewer');
  });

  it('pins a post to the top of the profile (Premium only)', async () => {
    const app = testApp();
    const me = await registerUser(app, 'Pinner', 'pinner@example.com');
    const older = await api.post(app, '/posts', me.token, { content: 'My first question here?' });
    await api.post(app, '/posts', me.token, { content: 'A newer thought about exams' });
    expect((await api.put(app, '/users/me/pinned-post', me.token, { post_id: older.body.id })).status).toBe(403);
    await grantPremium(me.id);
    expect((await api.put(app, '/users/me/pinned-post', me.token, { post_id: older.body.id })).status).toBe(200);
    const list = await api.get(app, `/users/${me.id}/posts`, me.token);
    expect(list.body.items[0].id).toBe(older.body.id);
    expect(list.body.pinned_post_id).toBe(older.body.id);
  });

  it('Labs: everyone sees ideas, Premium votes and suggests', async () => {
    const app = testApp();
    const me = await registerUser(app, 'Labber', 'labber@example.com');
    const suggest = await api.post(app, '/labs/ideas', me.token, { title: 'Dark mode for email' });
    expect(suggest.status).toBe(403);
    await grantPremium(me.id);
    const created = await api.post(app, '/labs/ideas', me.token, { title: 'Dark mode for email' });
    expect(created.status).toBe(201);
    expect(created.body.votes).toBe(1);
    const list = await api.get(app, '/labs/ideas', me.token);
    expect(list.body.premium).toBe(true);
    expect(list.body.items.some((i: { id: string }) => i.id === created.body.id)).toBe(true);
    expect((await api.del(app, `/labs/ideas/${created.body.id}/vote`, me.token)).status).toBe(204);
  });

  it('stickers are Premium', async () => {
    const app = testApp();
    const a = await registerUser(app, 'Asker', 'asker2@example.com');
    const b = await registerUser(app, 'Sticky', 'sticky@example.com');
    const post = await api.post(app, '/posts', a.token, { content: 'Shipped my first app!' });
    const free = await api.post(app, `/posts/${post.body.id}/comments`, b.token, { content: ':sticker:dev.shipped:' });
    expect(free.status).toBe(403);
    await grantPremium(b.id);
    const paid = await api.post(app, `/posts/${post.body.id}/comments`, b.token, { content: ':sticker:dev.shipped:' });
    expect(paid.status).toBe(201);
  });
});
