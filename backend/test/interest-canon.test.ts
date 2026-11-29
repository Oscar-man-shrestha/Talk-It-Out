import { afterAll, beforeAll, beforeEach, describe, expect, it } from 'vitest';
import { interestKey, matchKnown, samePhrase } from '../src/nlp/interestCanon';
import { api, closePool, ensureSchema, registerUser, resetDb, testApp } from './helpers';

beforeAll(ensureSchema);
beforeEach(resetDb);
afterAll(closePool);

describe('merging own-words interests (Run 148)', () => {
  it('ignores case, spacing, punctuation and plurals', () => {
    expect(interestKey('  Cars! ')).toBe('car');
    expect(interestKey('car')).toBe('car');
    expect(interestKey('Graph  Neural Networks')).toBe('graph neural network');
    expect(interestKey('Hobbies')).toBe('hobby');
  });

  it('merges small typos but keeps different words apart', () => {
    expect(samePhrase('crs', 'cars')).toBe(true);
    expect(samePhrase('cat', 'car')).toBe(false);
    expect(samePhrase('photograhpy', 'photography')).toBe(true);
    expect(samePhrase('chess', 'cheese')).toBe(false);
    expect(samePhrase('bars', 'cars')).toBe(false);
    expect(matchKnown('CARS', [{ label: 'Cars', users: 4 }, { label: 'Carts', users: 1 }])?.label).toBe('Cars');
  });

  it('many people typing cars, Cars and crs share one popular "Cars"', async () => {
    const app = testApp();
    const typed = ['crs', 'cars', 'Cars', 'car', 'CARS'];
    const users = [];
    for (const [i, t] of typed.entries()) {
      const u = await registerUser(app, `U${i}`, `u${i}@example.com`);
      users.push(u);
      const put = await api.put(app, '/users/me/interests', u.token, { interests: [], custom: [t] });
      expect(put.status).toBe(200);
    }
    // "crs" was renamed to the better spelling once "cars" arrived.
    const first = await api.get(app, '/users/me/interests', users[0].token);
    expect(first.body.custom).toEqual(['Cars']);
    for (const u of users.slice(1)) {
      expect((await api.get(app, '/users/me/interests', u.token)).body.custom).toEqual(['Cars']);
    }
    const newcomer = await registerUser(app, 'New', 'new@example.com');
    const seen = await api.get(app, '/users/me/interests', newcomer.token);
    expect(seen.body.popular).toEqual([{ label: 'Cars', users: 5 }]);
    // Someone who already has it is not offered it again.
    expect((await api.get(app, '/users/me/interests', users[2].token)).body.popular).toEqual([]);
  });

  it('a phrase naming a built-in interest becomes that interest', async () => {
    const app = testApp();
    const u = await registerUser(app, 'S', 's@example.com');
    const put = await api.put(app, '/users/me/interests', u.token, { interests: [], custom: ['startup', 'Origami'] });
    expect(put.body.interests).toEqual(['startups']);
    expect(put.body.custom).toEqual(['Origami']);
  });

  it('two people are not enough to make it popular', async () => {
    const app = testApp();
    for (const i of [1, 2]) {
      const u = await registerUser(app, `P${i}`, `p${i}@example.com`);
      await api.put(app, '/users/me/interests', u.token, { interests: [], custom: ['Origami'] });
    }
    const viewer = await registerUser(app, 'V', 'v@example.com');
    expect((await api.get(app, '/users/me/interests', viewer.token)).body.popular).toEqual([]);
  });
});

describe('best-guess post labels (Run 148)', () => {
  it('reads what a post is for when no label was picked', async () => {
    const { guessKind } = await import('../src/nlp/postKind');
    expect(guessKind('Hiring a Flutter intern', 'Paid, 3 months, remote.')).toBe('work');
    expect(guessKind(null, 'Looking for a teammate for the Smart India hackathon')).toBe('collab');
    expect(guessKind('Stuck on a segfault', 'My C code crashes when freeing a list.')).toBe('help');
    expect(guessKind('How do you run a calm retro?', 'Our retros turn into blame.')).toBe('doubt');
    expect(guessKind(null, 'Hello everyone, glad to be here.')).toBe('discussion');
  });

  it('a post sent without a label gets the guess; a picked one is kept', async () => {
    const app = testApp();
    const u = await registerUser(app, 'G', 'g@example.com');
    const guessed = await api.post(app, '/posts', u.token, { title: 'Why does my CNN overfit?', content: 'Validation loss rises after epoch 3.' });
    expect(guessed.body.kind).toBe('doubt');
    const picked = await api.post(app, '/posts', u.token, { title: 'Why does my CNN overfit?', content: 'Validation loss rises.', kind: 'discussion' });
    expect(picked.body.kind).toBe('discussion');
  });
});
