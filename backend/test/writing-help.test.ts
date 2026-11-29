import http from 'node:http';
import type { AddressInfo } from 'node:net';
import { afterAll, beforeAll, beforeEach, describe, expect, it } from 'vitest';
import { mergeAnalysis } from '../src/nlp/ensemble';
import { POST_TOPICS } from '../src/routes/feed';
import { api, closePool, ensureSchema, registerUser, resetDb, testApp } from './helpers';

beforeAll(ensureSchema);
beforeEach(resetDb);
afterAll(closePool);

type Handler = (path: string, body: Record<string, unknown>) => { status?: number; body: unknown };

/** A stand-in for the local assist service's JSON routes (Run 156). */
async function fakeAssist(handler: Handler) {
  const seen: { path: string; key: string; body: Record<string, unknown> }[] = [];
  const server = http.createServer((req, res) => {
    const chunks: Buffer[] = [];
    req.on('data', (c) => chunks.push(c));
    req.on('end', () => {
      const body = JSON.parse(Buffer.concat(chunks).toString() || '{}');
      seen.push({ path: req.url ?? '', key: String(req.headers['x-pipeline-key'] ?? ''), body });
      const out = handler(req.url ?? '', body);
      res.statusCode = out.status ?? 200;
      res.setHeader('Content-Type', 'application/json');
      res.end(JSON.stringify(out.body));
    });
  });
  await new Promise<void>((r) => server.listen(0, '127.0.0.1', r));
  const { port } = server.address() as AddressInfo;
  return { url: `http://127.0.0.1:${port}`, seen, close: () => server.close() };
}

const NEURAL = {
  engine: 'neural',
  kind: { id: 'collab', confidence: 0.9, scores: { collab: 0.9, help: 0.05, doubt: 0.05 } },
  topic: { id: 'projects', confidence: 0.8, scores: { projects: 0.8, ai_ml: 0.1, career: 0.1 } },
  tone: { id: 'neutral', confidence: 0.95 },
  toxicity: { score: 0.01, flag: null },
};

describe('rules + neural network (Run 156)', () => {
  it('agreeing signals give high confidence', () => {
    const merged = mergeAnalysis({ kind: 'collab', confidence: 0.9 }, 'projects', NEURAL, POST_TOPICS);
    expect(merged).toMatchObject({ kind: 'collab', topic: 'projects', tone: 'neutral', engine: 'neural', caution: null });
    expect(merged.confidence).toBeGreaterThan(0.85);
  });

  it('the network outvotes a weak "discussion" fallback from the rules', () => {
    const merged = mergeAnalysis({ kind: 'discussion', confidence: 0.5 }, null, NEURAL, POST_TOPICS);
    expect(merged.kind).toBe('collab');
  });

  it('a strong rule can outvote an unsure network', () => {
    const unsure = { ...NEURAL, kind: { id: 'doubt', confidence: 0.4, scores: { doubt: 0.4, work: 0.35, help: 0.25 } } };
    const merged = mergeAnalysis({ kind: 'work', confidence: 0.95 }, 'career', unsure, POST_TOPICS);
    expect(merged.kind).toBe('work');
  });

  it('neural toxicity adds a caution but never decides alone', () => {
    const rude = { ...NEURAL, toxicity: { score: 0.93, flag: 'identity_hate' } };
    const merged = mergeAnalysis({ kind: 'discussion', confidence: 0.5 }, null, rude, POST_TOPICS);
    expect(merged.caution).toMatch(/group of people/);
  });

  it('without the network the rules answer alone', () => {
    const merged = mergeAnalysis({ kind: 'help', confidence: 0.8 }, 'engineering', null, POST_TOPICS);
    expect(merged).toMatchObject({ kind: 'help', topic: 'engineering', tone: null, engine: 'rules' });
  });
});

describe('POST /posts/assist with the neural engine', () => {
  it('merges the network answer and reports the engine', async () => {
    const assist = await fakeAssist(() => ({ body: { ...NEURAL, tone: { id: 'frustrated', confidence: 0.9 } } }));
    const app = testApp({ assistUrl: assist.url, pipelineApiKey: 'k-test' });
    const user = await registerUser(app, 'Nia', 'nia@example.com');
    const res = await api.post(app, '/posts/assist', user.token, {
      title: 'Anyone up for a weekend build?',
      content: 'Thinking of making a study planner app',
    });
    expect(res.status).toBe(200);
    expect(res.body).toMatchObject({ kind: 'collab', topic: 'projects', tone: 'frustrated', engine: 'neural', blocked: null });
    expect(assist.seen[0]).toMatchObject({ path: '/analyze', key: 'k-test' });
    assist.close();
  });

  it('falls back to rules when the engine is down', async () => {
    const app = testApp({ assistUrl: 'http://127.0.0.1:9', pipelineApiKey: 'k-test' });
    const user = await registerUser(app, 'Ola', 'ola@example.com');
    const res = await api.post(app, '/posts/assist', user.token, { title: 'We are hiring interns', content: 'Stipend 20k, apply now' });
    expect(res.status).toBe(200);
    expect(res.body).toMatchObject({ kind: 'work', engine: 'rules', tone: null, caution: null });
  });

  it('shows a caution for hurtful wording the rules missed', async () => {
    const assist = await fakeAssist(() => ({ body: { ...NEURAL, toxicity: { score: 0.91, flag: 'insult' } } }));
    const app = testApp({ assistUrl: assist.url, pipelineApiKey: 'k-test' });
    const user = await registerUser(app, 'Pia', 'pia@example.com');
    const res = await api.post(app, '/posts/assist', user.token, { content: 'people like you never get anything right' });
    expect(res.body.caution).toMatch(/hurtful/);
    expect(res.body.blocked).toBeNull();
    assist.close();
  });
});

describe('POST /posts/rephrase (API.md 91)', () => {
  it('returns the rewrite in the chosen style', async () => {
    const assist = await fakeAssist(() => ({
      body: { title: 'How should I prepare for a backend interview?', details: 'I have two weeks.', style: 'clear', similarity: 0.91, unchanged: false },
    }));
    const app = testApp({ assistUrl: assist.url, pipelineApiKey: 'k-test' });
    const user = await registerUser(app, 'Ria', 'ria@example.com');
    const res = await api.post(app, '/posts/rephrase', user.token, { title: 'backend interview prep??', content: 'have 2 weeks', style: 'clear' });
    expect(res.status).toBe(200);
    expect(res.body).toEqual({
      title: 'How should I prepare for a backend interview?',
      content: 'I have two weeks.',
      style: 'clear',
      similarity: 0.91,
      unchanged: false,
    });
    expect(assist.seen[0].body).toEqual({ title: 'backend interview prep??', content: 'have 2 weeks', style: 'clear' });
    assist.close();
  });

  it('turns a meaning change into a calm message', async () => {
    const assist = await fakeAssist(() => ({ status: 422, body: { error: { code: 'meaning_changed' } } }));
    const app = testApp({ assistUrl: assist.url, pipelineApiKey: 'k-test' });
    const user = await registerUser(app, 'Sia', 'sia@example.com');
    const res = await api.post(app, '/posts/rephrase', user.token, { content: 'something', style: 'friendly' });
    expect(res.status).toBe(422);
    expect(res.body.error.message).toMatch(/keeps your meaning/);
    assist.close();
  });

  it('validates the draft and the style', async () => {
    const app = testApp({ assistUrl: 'http://127.0.0.1:9', pipelineApiKey: 'k-test' });
    const user = await registerUser(app, 'Tia', 'tia@example.com');
    expect((await api.post(app, '/posts/rephrase', user.token, { content: '  ' })).status).toBe(422);
    expect((await api.post(app, '/posts/rephrase', user.token, { content: 'x', style: 'pirate' })).status).toBe(422);
    const down = await api.post(app, '/posts/rephrase', user.token, { content: 'make this better' });
    expect(down.status).toBe(503);
  });
});

describe('POST /posts/translate (API.md 92)', () => {
  it('translates once and answers again from the cache', async () => {
    const assist = await fakeAssist(() => ({ body: { text: 'The exam is tomorrow and I am worried', target: 'en', similarity: 0.8, unchanged: false } }));
    const app = testApp({ assistUrl: assist.url, pipelineApiKey: 'k-test' });
    const user = await registerUser(app, 'Uma', 'uma@example.com');
    const first = await api.post(app, '/posts/translate', user.token, { text: 'Kal exam hai, tension ho rahi hai' });
    const second = await api.post(app, '/posts/translate', user.token, { text: 'Kal exam hai, tension ho rahi hai' });
    expect(first.body).toEqual({ text: 'The exam is tomorrow and I am worried', target: 'en', unchanged: false });
    expect(second.body).toEqual(first.body);
    expect(assist.seen).toHaveLength(1);
    assist.close();
  });
});

describe('GET /posts/:id/summary (API.md 93)', () => {
  it('needs three answers, sends no names, and caches', async () => {
    const assist = await fakeAssist(() => ({ body: { points: ['Practise system design daily.', 'Do mock interviews.'], answers_used: 3 } }));
    const app = testApp({ assistUrl: assist.url, pipelineApiKey: 'k-test' });
    const asker = await registerUser(app, 'Asker Person', 'asker@example.com');
    const helper = await registerUser(app, 'Helpful Hema', 'hema@example.com');
    const q = await api.post(app, '/posts', asker.token, { title: 'How to prepare for interviews?', content: 'Two weeks left' });
    const id = q.body.id;
    const answers = ['Practise system design every day', 'Do mock interviews with friends', 'Mock interviews and design practice help most'];
    await api.post(app, `/posts/${id}/comments`, helper.token, { content: answers[0] });
    await api.post(app, `/posts/${id}/comments`, helper.token, { content: answers[1] });
    const early = await api.get(app, `/posts/${id}/summary`, asker.token);
    expect(early.status).toBe(422);
    expect(early.body.error.code).toBe('too_few_answers');
    await api.post(app, `/posts/${id}/comments`, helper.token, { content: answers[2] });
    const res = await api.get(app, `/posts/${id}/summary`, asker.token);
    expect(res.status).toBe(200);
    expect(res.body).toEqual({ points: ['Practise system design daily.', 'Do mock interviews.'], answers_used: 3, total_answers: 3 });
    const sent = JSON.stringify(assist.seen[0].body);
    expect(sent).not.toContain('Hema');
    expect(sent).not.toContain('Asker Person');
    await api.get(app, `/posts/${id}/summary`, helper.token);
    expect(assist.seen).toHaveLength(1);
    assist.close();
  });
});

describe('POST /posts/similar with meaning-based matches', () => {
  it('adds questions that mean the same with different words', async () => {
    let candidateId = '';
    const assist = await fakeAssist((path, body) => {
      if (path === '/similar') {
        const candidates = body.candidates as Array<{ id: string; text: string }>;
        candidateId = candidates.find((c) => c.text.includes('middle'))?.id ?? '';
        return { body: { items: candidateId ? [{ id: candidateId, score: 0.81 }] : [] } };
      }
      return { body: NEURAL };
    });
    const app = testApp({ assistUrl: assist.url, pipelineApiKey: 'k-test' });
    const user = await registerUser(app, 'Vik', 'vik@example.com');
    await api.post(app, '/posts', user.token, { title: 'Aligning an element in the middle of the page', content: 'With CSS only' });
    const res = await api.post(app, '/posts/similar', user.token, { title: 'How do I center a div?', content: 'html question' });
    expect(res.status).toBe(200);
    expect(res.body.items.map((i: { id: string }) => i.id)).toContain(candidateId);
    expect(res.body.items[0].score).toBe(0.81);
    assist.close();
  });
});
