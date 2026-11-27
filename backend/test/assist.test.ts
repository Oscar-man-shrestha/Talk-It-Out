import supertest from 'supertest';
import { afterAll, beforeAll, beforeEach, describe, expect, it } from 'vitest';
import { api, closePool, ensureSchema, registerUser, resetDb, testApp } from './helpers';
import http from 'node:http';
import type { AddressInfo } from 'node:net';

beforeAll(ensureSchema);
beforeEach(resetDb);
afterAll(closePool);

/** A stand-in for the local assist service. */
async function fakeAssist(
  transcript: Record<string, unknown> = { text: 'please share the checklist', language: 'en', seconds: 2.1 },
): Promise<{ url: string; seen: { path: string; key: string; bytes: number }[]; close: () => void }> {
  const seen: { path: string; key: string; bytes: number }[] = [];
  const server = http.createServer((req, res) => {
    const chunks: Buffer[] = [];
    req.on('data', (c) => chunks.push(c));
    req.on('end', () => {
      const body = Buffer.concat(chunks);
      seen.push({ path: req.url ?? '', key: String(req.headers['x-pipeline-key'] ?? ''), bytes: body.length });
      res.setHeader('Content-Type', 'application/json');
      if (req.url?.startsWith('/transcribe')) {
        res.end(JSON.stringify(transcript));
      } else if (body.subarray(0, 5).toString() === '%PDF-' && body.length < 20) {
        res.statusCode = 422;
        res.end(JSON.stringify({ error: { code: 'no_text' } }));
      } else {
        res.end(JSON.stringify({ headline: 'Backend engineer', skills: ['Go'], experiences: [], educations: [] }));
      }
    });
  });
  await new Promise<void>((r) => server.listen(0, '127.0.0.1', r));
  const { port } = server.address() as AddressInfo;
  return { url: `http://127.0.0.1:${port}`, seen, close: () => server.close() };
}

describe('voice typing and resume reading (API.md 81)', () => {
  it('relays audio with the pipeline key and returns the text', async () => {
    const assist = await fakeAssist();
    const app = testApp({ assistUrl: assist.url, pipelineApiKey: 'k-test' });
    const user = await registerUser(app, 'Vee', 'vee@example.com');
    const res = await supertest(app)
      .post('/me/transcribe?language=hi')
      .set('Authorization', `Bearer ${user.token}`)
      .attach('file', Buffer.from('fake-webm-audio'), 'voice.webm');
    expect(res.status).toBe(200);
    expect(res.body).toEqual({ text: 'please share the checklist', language: 'en', detected: false, seconds: 2.1 });
    expect(assist.seen[0]).toMatchObject({ path: '/transcribe?language=hi', key: 'k-test' });
    assist.close();
  });

  it('passes the person\'s language hints, dropping unknown ones (Run 154)', async () => {
    const assist = await fakeAssist({ text: 'ನಮಸ್ಕಾರ', language: 'kn', detected: true, seconds: 1.2 });
    const app = testApp({ assistUrl: assist.url, pipelineApiKey: 'k-test' });
    const user = await registerUser(app, 'Hinter', 'hinter@example.com');
    const res = await supertest(app)
      .post('/me/transcribe?language=auto&hints=kn,xx,en,ml,hi')
      .set('Authorization', `Bearer ${user.token}`)
      .attach('file', Buffer.from('fake-wav-audio'), 'voice.wav');
    expect(res.status).toBe(200);
    expect(res.body).toMatchObject({ language: 'kn', detected: true });
    expect(assist.seen[0]).toMatchObject({ path: '/transcribe?language=auto&hints=kn,en,ml' });
    assist.close();
  });

  it('reads a resume into profile suggestions, and refuses other files', async () => {
    const assist = await fakeAssist();
    const app = testApp({ assistUrl: assist.url, pipelineApiKey: 'k-test' });
    const user = await registerUser(app, 'Res', 'res@example.com');
    const auth = { Authorization: `Bearer ${user.token}` };
    const ok = await supertest(app).post('/me/resume').set(auth).attach('file', Buffer.from('%PDF-1.7 a resume with enough bytes'), 'cv.pdf');
    expect(ok.status).toBe(200);
    expect(ok.body).toMatchObject({ headline: 'Backend engineer', skills: ['Go'], bio: '', location: '' });
    const png = await supertest(app).post('/me/resume').set(auth).attach('file', Buffer.from([0x89, 0x50, 0x4e, 0x47, 1, 2, 3]), 'x.png');
    expect(png.status).toBe(415);
    const empty = await supertest(app).post('/me/resume').set(auth).attach('file', Buffer.from('%PDF-1.4'), 'scan.pdf');
    expect(empty.status).toBe(422);
    expect(empty.body.error.code).toBe('no_text');
    assist.close();
  });

  it('needs sign-in, and says so when the helper is off or down', async () => {
    const off = testApp({ assistUrl: '', pipelineApiKey: 'k' });
    expect((await api.post(off, '/me/transcribe', '')).status).toBe(401);
    const u = await registerUser(off, 'Off', 'off@example.com');
    const r1 = await supertest(off).post('/me/transcribe').set('Authorization', `Bearer ${u.token}`).attach('file', Buffer.from('a'), 'a.webm');
    expect(r1.status).toBe(503);
    expect(r1.body.error.code).toBe('assist_off');
    const down = testApp({ assistUrl: 'http://127.0.0.1:9', pipelineApiKey: 'k' });
    const u2 = await registerUser(down, 'Down', 'down@example.com');
    const r2 = await supertest(down).post('/me/transcribe').set('Authorization', `Bearer ${u2.token}`).attach('file', Buffer.from('a'), 'a.webm');
    expect(r2.status).toBe(503);
    expect(r2.body.error.code).toBe('assist_unavailable');
  });
});
