/**
 * People discovery (API.md 52, 53, 54): fuzzy search, suggested people,
 * chosen @handles and feed interests.
 */
import { Router } from 'express';
import { Pool } from 'pg';
import { z } from 'zod';
import { ApiError, notFound, parseWith } from '../errors';
import { RequireAuth } from '../middleware/auth';
import { uniqueConstraint, withTransaction } from '../db';
import { matchPerson, NameMatchKind } from '../nlp/fuzzy';
import { fold } from '../nlp/text';
import { INTEREST_IDS, INTERESTS } from '../nlp/topics';
import {
  POPULAR_MIN_USERS,
  betterLabel,
  interestKey,
  matchKnown,
  rawKey,
  tidyLabel,
  type KnownInterest,
} from '../nlp/interestCanon';
import { mediaUrl } from './profiles';
import { blockedEitherWay, notBlockedSql, visiblePostSql } from '../blocks';
import { POST_SELECT, postJson } from './feed';
import { isPremium } from '../premium';
import { strikeIfReportedEnough } from '../strikes';

const userReportSchema = z.object({
  reason: z.enum(['spam', 'harassment', 'hate', 'fake', 'harmful', 'other'], {
    error: () => 'Choose a reason.',
  }),
});

const UUID_RE = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;

/** Instagram-style: 3-30 of a-z 0-9 . _, no leading/trailing or double dot. */
export const HANDLE_RE = /^(?!\.)(?!.*\.\.)(?!.*\.$)[a-z0-9._]{3,30}$/;
const RESERVED = new Set([
  'admin', 'administrator', 'support', 'help', 'api', 'root', 'system', 'talkitout',
  'talk_it_out', 'talk.it.out', 'moderator', 'controller', 'anonymous', 'me', 'settings',
  'null', 'undefined', 'official', 'security', 'staff',
]);

export function handleProblem(handle: string): string | null {
  if (handle.length < 3) return 'Handles need at least 3 characters.';
  if (handle.length > 30) return 'Handles can have at most 30 characters.';
  if (!/^[a-z0-9._]+$/.test(handle)) return 'Use only letters, numbers, dots and underscores.';
  if (!HANDLE_RE.test(handle)) return 'A dot cannot start or end a handle, or appear twice in a row.';
  if (RESERVED.has(handle)) return 'That handle is reserved.';
  return null;
}

/** Handle ideas made from a name, best first (not checked for availability). */
export function handleIdeas(name: string, seed: string): string[] {
  const parts = fold(name).split(/[^a-z0-9]+/).filter((p) => p.length > 0).slice(0, 3);
  if (parts.length === 0) parts.push('user');
  const [first, last] = [parts[0], parts[parts.length - 1]];
  // Stable numbers per person, so suggestions do not jump around.
  let hash = 0;
  for (const ch of seed) hash = (hash * 31 + ch.charCodeAt(0)) >>> 0;
  const n1 = 10 + (hash % 90);
  const n2 = 100 + ((hash >>> 8) % 900);
  const ideas = parts.length > 1
    ? [`${first}.${last}`, `${first}${last}`, `${first}_${last}`, `${first}.${last[0]}`,
      `${last}.${first}`, `${first}${last[0]}`, `${first}.${last}${n1}`, `${first}${n2}`, `${first}_${n1}`]
    : [first, `${first}.${n1}`, `${first}_${n1}`, `the.${first}`, `${first}${n2}`, `${first}.official`];
  return [...new Set(ideas.map((h) => h.slice(0, 30)))].filter((h) => handleProblem(h) === null);
}

async function availableHandles(pool: Pool, ideas: string[], max: number): Promise<string[]> {
  if (ideas.length === 0) return [];
  const { rows } = await pool.query<{ u: string }>(
    'SELECT lower(username) AS u FROM users WHERE lower(username) = ANY($1::text[])',
    [ideas],
  );
  const taken = new Set(rows.map((r) => r.u));
  return ideas.filter((h) => !taken.has(h)).slice(0, max);
}

const searchQuery = z.object({
  q: z.string().trim().min(1, 'Type a name to search.').max(60, 'Search is too long.'),
  group_id: z.string().regex(UUID_RE, 'Unknown group.').optional(),
  limit: z.coerce.number().int().min(1).max(25).default(12),
});

const suggestedQuery = z.object({
  group_id: z.string().regex(UUID_RE, 'Unknown group.').optional(),
  limit: z.coerce.number().int().min(1).max(25).default(12),
});

const handleBody = z.object({
  handle: z.string().trim().toLowerCase().transform((v) => v.replace(/^@+/, '')),
});

const feedSettingsBody = z.object({
  personalized: z.boolean({ error: () => 'Choose on or off.' }),
});

const interestsBody = z.object({
  interests: z
    .array(z.enum(INTEREST_IDS as [string, ...string[]], { error: () => 'Unknown interest.' }))
    .max(INTEREST_IDS.length),
  // Interests in your own words (Run 145, API.md 83). Omit to keep them.
  custom: z
    .array(
      z
        .string()
        .trim()
        .min(2, 'Interests need at least 2 characters.')
        .max(40, 'Interests can be at most 40 characters.'),
    )
    .max(15, 'You can add up to 15 of your own interests.')
    .optional(),
});

interface PersonRow {
  id: string;
  name: string;
  username: string;
  username_chosen: boolean;
  headline: string | null;
  avatar_media_id: string | null;
  shared_groups: number;
  in_group: boolean;
}

type Queryable = Pick<Pool, 'query'>;

/** Other people's own-words interests with how many people use each. */
async function knownCustom(db: Queryable, me: string): Promise<KnownInterest[]> {
  const { rows } = await db.query<{ label: string; users: string }>(
    `SELECT phrase AS label, count(DISTINCT user_id) AS users
       FROM user_custom_interests WHERE user_id <> $1
      GROUP BY phrase`,
    [me],
  );
  return rows.map((r) => ({ label: r.label, users: Number(r.users) }));
}

/**
 * Run 148: the spelling to store for a typed interest. A built-in
 * interest is added to `picks` instead (returns null). A phrase that
 * matches someone else's takes their spelling; when the typed one is the
 * better spelling of a rarely used typo ("cars" after "crs"), the typo is
 * renamed for everyone.
 */
async function canonicalLabel(
  db: Queryable,
  phrase: string,
  known: KnownInterest[],
  picks: string[],
): Promise<string | null> {
  const key = interestKey(phrase);
  const builtIn = INTERESTS.find(
    (i) => interestKey(i.label) === key || interestKey(i.id.replace(/_/g, ' ')) === key,
  );
  if (builtIn) {
    if (!picks.includes(builtIn.id)) picks.push(builtIn.id);
    return null;
  }
  const typed: KnownInterest = { label: tidyLabel(phrase), users: 0 };
  const match = matchKnown(phrase, known);
  if (!match) return typed.label;
  if (interestKey(match.label) === key) return match.label;
  // An established spelling (3+ people) always wins; otherwise the
  // longer spelling does, since a typo usually drops a letter.
  if (match.users > 2 || rawKey(phrase).length <= rawKey(match.label).length) {
    return match.label;
  }
  // The typed spelling wins: move the typo's users onto it.
  await db.query(
    `DELETE FROM user_custom_interests a
      WHERE a.phrase = $1
        AND EXISTS (SELECT 1 FROM user_custom_interests b
                     WHERE b.user_id = a.user_id AND lower(b.phrase) = lower($2))`,
    [match.label, typed.label],
  );
  await db.query('UPDATE user_custom_interests SET phrase = $2 WHERE phrase = $1', [
    match.label,
    typed.label,
  ]);
  match.label = typed.label;
  return typed.label;
}

/**
 * Own-words interests that at least POPULAR_MIN_USERS people share, after
 * merging spellings, minus the ones the caller already has.
 */
async function popularCustom(
  db: Queryable,
  mine: string[],
): Promise<{ label: string; users: number }[]> {
  const { rows } = await db.query<{ label: string; users: string }>(
    `SELECT phrase AS label, count(DISTINCT user_id) AS users
       FROM user_custom_interests GROUP BY phrase ORDER BY 2 DESC, 1`,
  );
  const groups: KnownInterest[] = [];
  for (const r of rows) {
    const item = { label: r.label, users: Number(r.users) };
    const into = matchKnown(item.label, groups);
    if (!into) {
      groups.push(item);
      continue;
    }
    const name = betterLabel(into, item).label;
    into.users += item.users;
    into.label = name;
  }
  const have = new Set(mine.map(interestKey));
  return groups
    .filter((g) => g.users >= POPULAR_MIN_USERS && !have.has(interestKey(g.label)))
    .sort((a, b) => b.users - a.users || a.label.localeCompare(b.label))
    .slice(0, 20);
}

function escapeLike(value: string): string {
  return value.replace(/[!%_]/g, (ch) => `!${ch}`);
}

export function createPeopleRouter(pool: Pool, requireAuth: RequireAuth): Router {
  const router = Router();
  router.use(requireAuth);

  async function checkGroup(groupId: string | undefined, userId: string): Promise<void> {
    if (!groupId) return;
    const { rows } = await pool.query(
      'SELECT 1 FROM group_members WHERE group_id = $1 AND user_id = $2',
      [groupId, userId],
    );
    if (!rows[0]) throw notFound('We could not find that group.');
  }

  function personJson(req: Parameters<typeof mediaUrl>[0], row: PersonRow, extra: Record<string, unknown>) {
    return {
      id: row.id,
      name: row.name,
      handle: row.username_chosen ? row.username : null,
      headline: row.headline ?? '',
      avatar_url: mediaUrl(req, row.avatar_media_id),
      shared_groups: Number(row.shared_groups),
      in_group: row.in_group,
      ...extra,
    };
  }

  const PERSON_COLUMNS = `
    u.id, u.name, u.username, u.username_chosen, p.headline, p.avatar_media_id,
    (SELECT count(*)::int FROM group_members a
       JOIN group_members b ON b.group_id = a.group_id
      WHERE a.user_id = $1 AND b.user_id = u.id) AS shared_groups,
    CASE WHEN $2::uuid IS NULL THEN false
         ELSE EXISTS (SELECT 1 FROM group_members g WHERE g.group_id = $2 AND g.user_id = u.id)
    END AS in_group`;

  // GET /users/search?q=&group_id= : fuzzy people search.
  router.get('/search', async (req, res) => {
    const query = parseWith(searchQuery, req.query);
    const me = req.user!.id;
    await checkGroup(query.group_id, me);
    const q = query.q.toLowerCase().replace(/^@+/, '').trim();
    if (q.length === 0) {
      res.json({ items: [], similar_only: false });
      return;
    }
    const rows = await withTransaction(pool, async (client) => {
      // Lower thresholds than the defaults: candidates are re-ranked below.
      await client.query("SET LOCAL pg_trgm.similarity_threshold = 0.2");
      await client.query("SET LOCAL pg_trgm.word_similarity_threshold = 0.3");
      const result = await client.query<PersonRow>(
        `SELECT ${PERSON_COLUMNS}
         FROM users u
         LEFT JOIN user_profiles p ON p.user_id = u.id
         WHERE u.id <> $1 AND ${notBlockedSql('$1', 'u.id')} AND (
           lower(u.username) = $3
           OR lower(u.name) LIKE $4 ESCAPE '!'
           OR (u.username_chosen AND lower(u.username) LIKE $5 ESCAPE '!')
           OR lower(u.name) % $3
           OR $3 <% lower(u.name)
           OR (u.username_chosen AND $3 <% lower(u.username))
           OR talk_name_sounds(u.name) && talk_name_sounds($3)
         )
         -- Best candidates first, so a large user base never pushes an
         -- exact match out of the re-ranked window.
         ORDER BY (lower(u.username) = $3) DESC,
                  (lower(u.name) LIKE $5 ESCAPE '!') DESC,
                  greatest(similarity(lower(u.name), $3), word_similarity($3, lower(u.name))) DESC
         LIMIT 300`,
        [me, query.group_id ?? null, q, `%${escapeLike(q)}%`, `${escapeLike(q)}%`],
      );
      return result.rows;
    });

    const scored: { row: PersonRow; score: number; kind: NameMatchKind }[] = [];
    for (const row of rows) {
      const m = matchPerson(q, {
        name: row.name,
        username: row.username,
        usernameChosen: row.username_chosen,
      });
      if (!m) continue;
      // People you share groups with come first among equal matches,
      // as on Instagram.
      const social = 0.05 * Math.min(Number(row.shared_groups), 3);
      scored.push({ row, score: m.score + social, kind: m.kind });
    }
    scored.sort((a, b) => b.score - a.score || a.row.name.localeCompare(b.row.name));
    const top = scored.slice(0, query.limit);
    res.json({
      items: top.map((s) => personJson(req, s.row, { match: s.kind })),
      // True when nothing matched exactly or by prefix: the app says
      // "Showing similar names".
      similar_only: top.length > 0 && top.every((s) => s.kind !== 'exact' && s.kind !== 'prefix'),
    });
  });

  // GET /users/suggested?group_id= : people you may know.
  router.get('/suggested', async (req, res) => {
    const query = parseWith(suggestedQuery, req.query);
    const me = req.user!.id;
    await checkGroup(query.group_id, me);
    const { rows } = await pool.query<PersonRow & { liked_their_post: boolean }>(
      `WITH candidates AS (
         SELECT b.user_id AS id FROM group_members a
           JOIN group_members b ON b.group_id = a.group_id
          WHERE a.user_id = $1 AND b.user_id <> $1
         UNION
         SELECT p.author_id FROM post_likes l JOIN posts p ON p.id = l.post_id
          WHERE l.user_id = $1 AND p.author_id <> $1
         UNION
         SELECT p.author_id FROM comments c JOIN posts p ON p.id = c.post_id
          WHERE c.author_id = $1 AND p.author_id <> $1
       )
       SELECT * FROM (
         SELECT ${PERSON_COLUMNS},
                EXISTS (SELECT 1 FROM post_likes l JOIN posts pp ON pp.id = l.post_id
                         WHERE l.user_id = $1 AND pp.author_id = u.id) AS liked_their_post
         FROM candidates c
         JOIN users u ON u.id = c.id AND ${notBlockedSql('$1', 'u.id')}
         LEFT JOIN user_profiles p ON p.user_id = u.id
       ) s
       WHERE NOT s.in_group
       ORDER BY s.shared_groups DESC, s.liked_their_post DESC, s.name ASC
       LIMIT $3`,
      [me, query.group_id ?? null, query.limit],
    );
    res.json({
      items: rows.map((row) => {
        const shared = Number(row.shared_groups);
        const reason = shared > 1
          ? `In ${shared} of your groups`
          : shared === 1
            ? 'In one of your groups'
            : 'You liked their question';
        return personJson(req, row, { reason });
      }),
    });
  });

  // GET /users/handle-available?handle= : live check while typing.
  router.get('/handle-available', async (req, res) => {
    const { handle } = parseWith(handleBody, { handle: req.query.handle ?? '' });
    const me = req.user!.id;
    const { rows } = await pool.query<{ id: string; name: string }>(
      'SELECT id, name FROM users WHERE id = $1',
      [me],
    );
    const problem = handleProblem(handle);
    let available = problem === null;
    if (available) {
      const taken = await pool.query(
        'SELECT 1 FROM users WHERE lower(username) = $1 AND id <> $2',
        [handle, me],
      );
      available = taken.rows.length === 0;
    }
    const suggestions = available
      ? []
      : await availableHandles(pool, handleIdeas(`${rows[0]?.name ?? ''} ${handle}`.trim(), me), 4);
    res.json({
      handle,
      available,
      problem: problem ?? (available ? null : 'That handle is taken.'),
      suggestions,
    });
  });

  // GET /users/me/handle : the current handle (if chosen) and ideas.
  router.get('/me/handle', async (req, res) => {
    const me = req.user!.id;
    const { rows } = await pool.query(
      'SELECT name, username, username_chosen FROM users WHERE id = $1',
      [me],
    );
    const row = rows[0];
    res.json({
      handle: row.username_chosen ? row.username : null,
      suggestions: await availableHandles(pool, handleIdeas(row.name, me), 5),
    });
  });

  // PUT /users/me/handle {handle}
  router.put('/me/handle', async (req, res) => {
    const { handle } = parseWith(handleBody, req.body);
    const me = req.user!.id;
    const problem = handleProblem(handle);
    if (problem) throw new ApiError(422, 'validation', problem);
    try {
      const { rows } = await pool.query(
        `UPDATE users SET username = $2, username_chosen = true
         WHERE id = $1 AND NOT EXISTS (
           SELECT 1 FROM users o WHERE lower(o.username) = $2 AND o.id <> $1)
         RETURNING name`,
        [me, handle],
      );
      if (!rows[0]) throw new Error('taken');
    } catch (err) {
      if (err instanceof Error && (err.message === 'taken' || uniqueConstraint(err) === 'users_username_key')) {
        const { rows } = await pool.query('SELECT name FROM users WHERE id = $1', [me]);
        const suggestions = await availableHandles(pool, handleIdeas(`${rows[0]?.name ?? ''}`, me), 4);
        res.status(409).json({
          error: { code: 'handle_taken', message: 'That handle is taken.' },
          suggestions,
        });
        return;
      }
      throw err;
    }
    res.json({ handle });
  });

  // GET /users/me/blocked : people you blocked, newest first.
  router.get('/me/blocked', async (req, res) => {
    const { rows } = await pool.query(
      `SELECT u.id, u.name, u.username, u.username_chosen, p.avatar_media_id
       FROM user_blocks b
       JOIN users u ON u.id = b.blocked_id
       LEFT JOIN user_profiles p ON p.user_id = u.id
       WHERE b.blocker_id = $1
       ORDER BY b.created_at DESC`,
      [req.user!.id],
    );
    res.json({
      items: rows.map((r) => ({
        id: r.id,
        name: r.name,
        handle: r.username_chosen ? r.username : null,
        avatar_url: mediaUrl(req, r.avatar_media_id),
      })),
    });
  });

  // POST/DELETE /users/:id/block (API.md 59)
  router.post('/:userId/block', async (req, res) => {
    const target = req.params.userId;
    if (!UUID_RE.test(target)) throw notFound('We could not find that person.');
    if (target === req.user!.id) throw new ApiError(422, 'validation', 'You cannot block yourself.');
    const exists = await pool.query('SELECT 1 FROM users WHERE id = $1', [target]);
    if (!exists.rows[0]) throw notFound('We could not find that person.');
    await pool.query(
      `INSERT INTO user_blocks (blocker_id, blocked_id) VALUES ($1, $2)
       ON CONFLICT DO NOTHING`,
      [req.user!.id, target],
    );
    res.status(204).end();
  });

  router.delete('/:userId/block', async (req, res) => {
    const target = req.params.userId;
    if (!UUID_RE.test(target)) throw notFound('We could not find that person.');
    await pool.query('DELETE FROM user_blocks WHERE blocker_id = $1 AND blocked_id = $2', [
      req.user!.id,
      target,
    ]);
    res.status(204).end();
  });

  // POST /users/:id/report {reason} (API.md 86): report an account.
  // Enough distinct reports give the account a strike (src/strikes.ts).
  router.post('/:userId/report', async (req, res) => {
    const target = req.params.userId;
    if (!UUID_RE.test(target)) throw notFound('We could not find that person.');
    if (target === req.user!.id) throw new ApiError(422, 'validation', 'You cannot report yourself.');
    const body = parseWith(userReportSchema, req.body);
    const exists = await pool.query('SELECT 1 FROM users WHERE id = $1', [target]);
    if (!exists.rows[0]) throw notFound('We could not find that person.');
    const inserted = await pool.query(
      `INSERT INTO user_reports (user_id, reporter_id, reason) VALUES ($1, $2, $3)
       ON CONFLICT (user_id, reporter_id) DO UPDATE SET reason = EXCLUDED.reason
       RETURNING (xmax = 0) AS fresh`,
      [target, req.user!.id, body.reason],
    );
    if (inserted.rows[0]?.fresh) {
      const { rows } = await pool.query<{ n: number }>(
        'SELECT count(*)::int AS n FROM user_reports WHERE user_id = $1',
        [target],
      );
      await strikeIfReportedEnough(pool, target, rows[0].n);
    }
    res.status(204).end();
  });

  // PUT /users/me/pinned-post {post_id|null} (Premium, API.md 88): one of
  // your posts stays at the top of your profile, like X.
  router.put('/me/pinned-post', async (req, res) => {
    const me = req.user!.id;
    if (!(await isPremium(pool, me))) {
      throw new ApiError(403, 'premium_required', 'Pinning a post to your profile is a Premium feature.');
    }
    const postId = req.body?.post_id ?? null;
    if (postId !== null) {
      if (typeof postId !== 'string' || !UUID_RE.test(postId)) throw notFound();
      const { rows } = await pool.query('SELECT 1 FROM posts WHERE id = $1 AND author_id = $2', [postId, me]);
      if (!rows[0]) throw notFound('You can pin only your own posts.');
    }
    await pool.query('UPDATE users SET pinned_post_id = $2 WHERE id = $1', [me, postId]);
    res.json({ pinned_post_id: postId });
  });

  // GET /users/me/profile-views (API.md 88): how many people viewed your
  // profile in 30 days; with Premium, who they were, like LinkedIn.
  router.get('/me/profile-views', async (req, res) => {
    const me = req.user!.id;
    const premium = await isPremium(pool, me);
    const { rows: count } = await pool.query<{ n: number }>(
      `SELECT count(DISTINCT viewer_id)::int AS n FROM profile_views
       WHERE profile_id = $1 AND viewed_at > now() - interval '30 days'`,
      [me],
    );
    let viewers: unknown[] = [];
    if (premium) {
      const { rows } = await pool.query(
        `SELECT u.id, u.name, u.username, u.username_chosen, up.avatar_media_id, up.headline,
                max(v.viewed_at) AS viewed_at
         FROM profile_views v
         JOIN users u ON u.id = v.viewer_id
         LEFT JOIN user_profiles up ON up.user_id = u.id
         WHERE v.profile_id = $1 AND v.viewed_at > now() - interval '30 days'
           AND ${notBlockedSql('$1', 'u.id')}
         GROUP BY u.id, u.name, u.username, u.username_chosen, up.avatar_media_id, up.headline
         ORDER BY max(v.viewed_at) DESC
         LIMIT 50`,
        [me],
      );
      viewers = rows.map((r) => ({
        id: r.id,
        name: r.name,
        handle: r.username_chosen ? r.username : null,
        headline: r.headline ?? '',
        avatar_url: mediaUrl(req, r.avatar_media_id),
        viewed_at: new Date(r.viewed_at).toISOString(),
      }));
    }
    res.json({ count: count[0].n, locked: !premium, viewers });
  });

  // GET /users/:id/posts : someone's public questions, newest first.
  router.get('/:userId/posts', async (req, res) => {
    const target = req.params.userId;
    if (!UUID_RE.test(target)) throw notFound('We could not find that person.');
    const me = req.user!.id;
    if (target !== me && (await blockedEitherWay(pool, me, target))) {
      throw notFound('We could not find that person.');
    }
    const { rows } = await pool.query(
      `${POST_SELECT}
       WHERE p.author_id = $2 AND ${visiblePostSql('$1')}
       ORDER BY (p.id = (SELECT pinned_post_id FROM users WHERE id = $2)) DESC NULLS LAST,
                p.created_at DESC
       LIMIT 100`,
      [me, target],
    );
    const { rows: pin } = await pool.query('SELECT pinned_post_id FROM users WHERE id = $1', [target]);
    res.json({
      items: rows.map((r) => postJson(r, req)),
      pinned_post_id: pin[0]?.pinned_post_id ?? null,
    });
  });

  // GET /users/me/interests
  router.get('/me/interests', async (req, res) => {
    const me = req.user!.id;
    const [picked, user, custom] = await Promise.all([
      pool.query<{ interest: string }>(
        'SELECT interest FROM user_interests WHERE user_id = $1 ORDER BY created_at, interest',
        [me],
      ),
      pool.query('SELECT interests_set_at, personalized FROM users WHERE id = $1', [me]),
      pool.query<{ phrase: string }>(
        'SELECT phrase FROM user_custom_interests WHERE user_id = $1 ORDER BY created_at, phrase',
        [me],
      ),
    ]);
    res.json({
      interests: picked.rows.map((r) => r.interest).filter((id) => INTEREST_IDS.includes(id)),
      custom: custom.rows.map((r) => r.phrase),
      chosen: user.rows[0]?.interests_set_at != null,
      personalized: user.rows[0]?.personalized !== false,
      available: INTERESTS.map(({ id, label, icon, blurb }) => ({ id, label, icon, blurb })),
      popular: await popularCustom(pool, custom.rows.map((r) => r.phrase)),
    });
  });

  // PUT /users/me/interests {interests: [...]} : replaces the picks. An
  // empty list is allowed (the person skipped the picker).
  router.put('/me/interests', async (req, res) => {
    const body = parseWith(interestsBody, req.body);
    const me = req.user!.id;
    const unique = [...new Set(body.interests)];
    await withTransaction(pool, async (client) => {
      if (body.custom) {
        await client.query('DELETE FROM user_custom_interests WHERE user_id = $1', [me]);
        const known = await knownCustom(client, me);
        const seen = new Set<string>();
        for (const phrase of body.custom) {
          const label = await canonicalLabel(client, phrase, known, unique);
          if (label === null) continue; // became a built-in interest
          const key = interestKey(label);
          if (!key || seen.has(key)) continue;
          seen.add(key);
          await client.query(
            'INSERT INTO user_custom_interests (user_id, phrase, created_at) VALUES ($1, $2, clock_timestamp())',
            [me, label],
          );
        }
      }
      await client.query('DELETE FROM user_interests WHERE user_id = $1', [me]);
      if (unique.length > 0) {
        await client.query(
          `INSERT INTO user_interests (user_id, interest)
           SELECT $1, x FROM unnest($2::text[]) AS x`,
          [me, unique],
        );
      }
      await client.query('UPDATE users SET interests_set_at = now() WHERE id = $1', [me]);
    });
    const custom = await pool.query<{ phrase: string }>(
      'SELECT phrase FROM user_custom_interests WHERE user_id = $1 ORDER BY created_at, phrase',
      [me],
    );
    res.json({ interests: unique, custom: custom.rows.map((r) => r.phrase), chosen: true });
  });

  // GET/PUT /users/me/feed-settings {personalized}
  router.get('/me/feed-settings', async (req, res) => {
    const { rows } = await pool.query('SELECT personalized FROM users WHERE id = $1', [req.user!.id]);
    res.json({ personalized: rows[0]?.personalized !== false });
  });

  router.put('/me/feed-settings', async (req, res) => {
    const body = parseWith(feedSettingsBody, req.body);
    await pool.query('UPDATE users SET personalized = $2 WHERE id = $1', [req.user!.id, body.personalized]);
    res.json({ personalized: body.personalized });
  });

  return router;
}
