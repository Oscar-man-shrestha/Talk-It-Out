/**
 * Personalised feed, feed search, topic suggestions and feed signals
 * (API.md 55, 56). Mounted at /posts before the main feed router so these
 * paths are not taken by GET /posts/:postId.
 */
import { NextFunction, Request, Response, Router } from 'express';
import { Pool } from 'pg';
import { z } from 'zod';
import { ApiError, badRequest, notFound, parseWith } from '../errors';
import { RequireAuth } from '../middleware/auth';
import { decodeCursor, encodeCursor } from '../pagination';
import { EngagedPost, rankForYou, RankPost, searchPosts, similarPosts } from '../nlp/rank';
import { classify, interestById } from '../nlp/topics';
import { trendingPhrases, trendingTopics } from '../nlp/trending';
import { POST_KINDS, POST_SELECT, POST_TOPICS, postJson, PostRow } from './feed';
import { notBlockedSql, REPORT_HIDE_THRESHOLD, visiblePostSql } from '../blocks';
import { mediaUrl } from './profiles';
import { branchOf, BRANCHES } from './discover';
import { isPremium } from '../premium';
import { AssistClient } from '../assistClient';

const UUID_RE = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;

// Candidate window for ranking: recent posts only, so a request stays fast.
const CANDIDATE_DAYS = 120;
const CANDIDATE_LIMIT = 400;
const SEARCH_LIMIT = 1000;

const SIGNAL_WEIGHTS = { like: 0.5, comment: 1, save: 0.75, open: 0.2 } as const;
const NOT_INTERESTED_WEIGHT = 1.5;

const forYouQuery = z.object({
  limit: z.coerce.number().int().min(1).max(50).default(20),
  cursor: z.string().optional(),
  // Post label filter (API.md 82).
  kind: z.enum(POST_KINDS, { error: () => 'Unknown label.' }).optional(),
});

const searchQuery = z.object({
  q: z.string().trim().min(1, 'Type something to search.').max(120, 'Search is too long.'),
  limit: z.coerce.number().int().min(1).max(50).default(30),
});

const classifyBody = z.object({
  title: z.string().max(150).nullish(),
  content: z.string().max(5000).default(''),
});

const signalBody = z.object({
  kind: z.enum(['open', 'save', 'not_interested'], { error: () => 'Unknown signal.' }),
  // false undoes it (unsave, "show again").
  on: z.boolean().default(true),
});

type Row = PostRow & { in_my_groups: boolean; engaged_by_me: boolean };

export function createFeedDiscoveryRouter(pool: Pool, requireAuth: RequireAuth, assist?: AssistClient): Router {
  const router = Router();
  router.use(requireAuth);

  // GET /posts?mode=for_you : falls through to the plain feed otherwise.
  router.get('/', async (req: Request, res: Response, next: NextFunction) => {
    if (req.query.mode !== 'for_you') {
      next();
      return;
    }
    const query = parseWith(forYouQuery, req.query);
    let offset = 0;
    if (query.cursor) {
      const c = decodeCursor(query.cursor);
      const n = Number.parseInt(c.i, 10);
      if (c.t !== 'for_you' || !Number.isInteger(n) || n < 0) {
        throw badRequest('invalid_cursor', 'That page link is no longer valid.');
      }
      offset = n;
    }
    const me = req.user!.id;
    const settings = await pool.query('SELECT personalized FROM users WHERE id = $1', [me]);
    const personalized = settings.rows[0]?.personalized !== false;

    const [candidates, engaged, dismissed, picked] = await Promise.all([
      pool.query<Row>(
        `SELECT q.*,
                EXISTS (SELECT 1 FROM group_members a
                          JOIN group_members b ON b.group_id = a.group_id
                         WHERE a.user_id = $1 AND b.user_id = q.author_id
                           AND q.author_id <> $1) AS in_my_groups,
                (q.my_reaction OR EXISTS (SELECT 1 FROM comments c
                                           WHERE c.post_id = q.id AND c.author_id = $1)) AS engaged_by_me
         FROM (${POST_SELECT}
               WHERE p.created_at > now() - make_interval(days => $2)
                 AND ${visiblePostSql('$1')}
                 AND ($4::text IS NULL OR p.kind = $4::text)
               ORDER BY p.created_at DESC
               LIMIT $3) q`,
        [me, CANDIDATE_DAYS, CANDIDATE_LIMIT, query.kind ?? null],
      ),
      pool.query<{ title: string | null; content: string; topic: string | null; weight: number; at: Date }>(
        `SELECT p.title, p.content, p.topic, e.weight::float8 AS weight, e.at
         FROM (
           SELECT post_id, ${SIGNAL_WEIGHTS.like} AS weight, created_at AS at
             FROM post_likes WHERE user_id = $1
           UNION ALL
           SELECT post_id, ${SIGNAL_WEIGHTS.comment}, max(created_at)
             FROM comments WHERE author_id = $1 GROUP BY post_id
           UNION ALL
           SELECT post_id,
                  CASE kind WHEN 'save' THEN ${SIGNAL_WEIGHTS.save} ELSE ${SIGNAL_WEIGHTS.open} END,
                  created_at
             FROM feed_events WHERE user_id = $1 AND kind IN ('save', 'open')
         ) e
         JOIN posts p ON p.id = e.post_id
         WHERE e.at > now() - interval '180 days' AND p.author_id <> $1
         ORDER BY e.at DESC
         LIMIT 200`,
        [me],
      ),
      pool.query<{ id: string; title: string | null; content: string; topic: string | null }>(
        `SELECT p.id, p.title, p.content, p.topic
         FROM feed_events e JOIN posts p ON p.id = e.post_id
         WHERE e.user_id = $1 AND e.kind = 'not_interested'
           AND e.created_at > now() - interval '180 days'`,
        [me],
      ),
      pool.query<{ interest: string }>('SELECT interest FROM user_interests WHERE user_id = $1', [me]),
    ]);
    const customRows = await pool.query<{ phrase: string }>(
      'SELECT phrase FROM user_custom_interests WHERE user_id = $1',
      [me],
    );

    const disliked = new Map<string, number>();
    for (const d of dismissed.rows) {
      for (const t of classify(d.title, d.content, d.topic)) {
        disliked.set(t.id, (disliked.get(t.id) ?? 0) + NOT_INTERESTED_WEIGHT * t.score);
      }
    }
    const byId = new Map(candidates.rows.map((r) => [r.id, r]));
    const ranked = rankForYou(
      candidates.rows.map((r): RankPost => ({
        id: r.id,
        title: r.title,
        content: r.content,
        topic: r.topic,
        authorId: r.author_id,
        createdAt: r.created_at,
        likes: Number(r.reaction_count),
        comments: Number(r.comment_count),
        inMyGroups: personalized && r.in_my_groups,
        engagedByMe: r.engaged_by_me,
        authorPremium: r.author_premium === true,
      })),
      // Personalisation off: only popularity and freshness, plus the posts
      // the person explicitly hid.
      {
        userId: me,
        picked: personalized ? picked.rows.map((r) => r.interest) : [],
        engaged: personalized
          ? engaged.rows.map((e): EngagedPost => ({ ...e, weight: Number(e.weight) }))
          : [],
        hidden: new Set(dismissed.rows.map((d) => d.id)),
        disliked: personalized ? disliked : new Map(),
        now: new Date(),
        custom: personalized ? customRows.rows.map((r) => r.phrase) : [],
      },
    );

    const page = ranked.slice(offset, offset + query.limit);
    const nextOffset = offset + page.length;
    res.json({
      items: page.map((r) => ({
        ...postJson(byId.get(r.id)!, req),
        reason: r.reason,
        interests: r.interests,
      })),
      next_cursor: nextOffset < ranked.length ? encodeCursor({ t: 'for_you', i: String(nextOffset) }) : null,
    });
  });

  // GET /posts/search?q= : ranked, typo-tolerant search.
  // GET /posts/trending (API.md 94): topics and phrases rising this week.
  // Computed over the public feed at most every 10 minutes; reported posts
  // past the hide threshold never count.
  let trendCache: { at: number; body: unknown } | null = null;
  router.get('/trending', async (_req, res) => {
    if (trendCache && Date.now() - trendCache.at < 10 * 60 * 1000) {
      res.json(trendCache.body);
      return;
    }
    const { rows } = await pool.query(
      `SELECT p.title, p.content, p.topic, p.created_at, p.author_id,
              (SELECT count(*)::int FROM post_likes l WHERE l.post_id = p.id)
                + (SELECT count(*)::int FROM comments c WHERE c.post_id = p.id) AS engagement
       FROM posts p
       WHERE p.created_at > now() - interval '28 days'
         AND (SELECT count(*) FROM post_reports ar WHERE ar.post_id = p.id) < ${REPORT_HIDE_THRESHOLD}
       ORDER BY p.created_at DESC
       LIMIT 2000`,
    );
    const docs = rows.map((r) => ({
      title: r.title as string | null,
      content: String(r.content),
      topic: (r.topic as string | null) ?? null,
      createdAt: new Date(r.created_at),
      engagement: Number(r.engagement) || 0,
      authorId: String(r.author_id),
    }));
    const now = new Date();
    const body = {
      phrases: trendingPhrases(docs, now, 8),
      topics: trendingTopics(docs, now, POST_TOPICS),
    };
    trendCache = { at: Date.now(), body };
    res.json(body);
  });

  // GET /posts/top-helpers (API.md 95): who helped most this week. Points
  // are upvotes on answers (not their own) cast this week, plus 5 for each
  // answer chosen as best this week. Suspended, banned and blocked people
  // are left out.
  router.get('/top-helpers', async (req, res) => {
    const me = req.user!.id;
    const { rows } = await pool.query(
      `WITH points AS (
         SELECT c.author_id AS id, count(*)::int AS points
         FROM comment_votes v JOIN comments c ON c.id = v.comment_id
         WHERE v.created_at > now() - interval '7 days' AND v.user_id <> c.author_id
         GROUP BY c.author_id
         UNION ALL
         SELECT c.author_id, 5 * count(*)::int
         FROM posts p JOIN comments c ON c.id = p.best_comment_id
         WHERE c.created_at > now() - interval '7 days' AND p.author_id <> c.author_id
         GROUP BY c.author_id)
       SELECT u.id, u.name, u.username, u.username_chosen,
              (SELECT up.avatar_media_id FROM user_profiles up WHERE up.user_id = u.id) AS avatar_media_id,
              sum(points.points)::int AS points
       FROM points JOIN users u ON u.id = points.id
       WHERE u.banned_at IS NULL
         AND (u.suspended_until IS NULL OR u.suspended_until < now())
         AND ${notBlockedSql('$1', 'u.id')}
       GROUP BY u.id
       ORDER BY points DESC, u.name ASC
       LIMIT 10`,
      [me],
    );
    res.json({
      items: rows.map((r) => ({
        id: r.id,
        name: r.name,
        handle: r.username_chosen ? r.username : null,
        avatar_url: mediaUrl(req, r.avatar_media_id),
        points: Number(r.points),
        is_me: r.id === me,
      })),
    });
  });

  // GET /posts/:postId/insights (API.md 97): how your own question is
  // doing. Free: people who opened it, saves, likes, answers. Premium: opens
  // per day for 7 days and readers by branch. The breakdown only shows
  // groups of 3 or more people and needs 5 readers, so nobody can be picked
  // out. Opens are recorded only for people with personalisation on.
  router.get('/:postId/insights', async (req, res) => {
    const postId = req.params.postId;
    if (!UUID_RE.test(postId)) throw notFound();
    const me = req.user!.id;
    const post = await pool.query<{ author_id: string }>('SELECT author_id FROM posts WHERE id = $1', [postId]);
    if (!post.rows[0]) throw notFound();
    if (post.rows[0].author_id !== me) {
      throw new ApiError(403, 'forbidden', 'Only the person who asked can see these numbers.');
    }
    const counts = await pool.query<{ views: number; saves: number; likes: number; answers: number }>(
      `SELECT (SELECT count(*)::int FROM feed_events e WHERE e.post_id = $1 AND e.kind = 'open' AND e.user_id <> $2) AS views,
              (SELECT count(*)::int FROM feed_events e WHERE e.post_id = $1 AND e.kind = 'save' AND e.user_id <> $2) AS saves,
              (SELECT count(*)::int FROM post_likes l WHERE l.post_id = $1) AS likes,
              (SELECT count(*)::int FROM comments c WHERE c.post_id = $1) AS answers`,
      [postId, me],
    );
    const premium = await isPremium(pool, me);
    let viewsByDay: Array<{ day: string; views: number }> | null = null;
    let audience: { total: number; groups: Array<{ label: string; people: number }> } | null = null;
    if (premium) {
      const days = await pool.query<{ day: string; views: number }>(
        `SELECT to_char(d::date, 'YYYY-MM-DD') AS day,
                (SELECT count(*)::int FROM feed_events e
                  WHERE e.post_id = $1 AND e.kind = 'open' AND e.user_id <> $2
                    AND e.created_at::date = d::date) AS views
         FROM generate_series(current_date - 6, current_date, interval '1 day') AS d
         ORDER BY d`,
        [postId, me],
      );
      viewsByDay = days.rows;
      const readers = await pool.query<{ fields: string | null }>(
        `SELECT (SELECT string_agg(ed.field_of_study || ' ' || ed.degree, ' ; ')
                   FROM user_educations ed WHERE ed.user_id = e.user_id) AS fields
         FROM feed_events e
         WHERE e.post_id = $1 AND e.kind = 'open' AND e.user_id <> $2`,
        [postId, me],
      );
      const total = readers.rows.length;
      if (total >= 5) {
        const tally = new Map<string, number>();
        for (const r of readers.rows) {
          const id = branchOf(r.fields);
          const label = id ? (BRANCHES.find((b) => b.id === id)?.label ?? 'Other') : 'Other';
          tally.set(label, (tally.get(label) ?? 0) + 1);
        }
        let other = 0;
        const groups: Array<{ label: string; people: number }> = [];
        for (const [label, people] of tally) {
          if (label !== 'Other' && people >= 3) groups.push({ label, people });
          else other += people;
        }
        groups.sort((a, b) => b.people - a.people || a.label.localeCompare(b.label));
        if (other > 0) groups.push({ label: 'Other', people: other });
        audience = { total, groups };
      }
    }
    res.json({ ...counts.rows[0], premium, views_by_day: viewsByDay, audience });
  });

  router.get('/search', async (req, res) => {
    const query = parseWith(searchQuery, req.query);
    const { rows } = await pool.query<PostRow>(
      `${POST_SELECT} WHERE ${visiblePostSql('$1')} ORDER BY p.created_at DESC LIMIT $2`,
      [req.user!.id, SEARCH_LIMIT],
    );
    const result = searchPosts(rows, query.q);
    const byId = new Map(rows.map((r) => [r.id, r]));
    res.json({
      items: result.ids.slice(0, query.limit).map((id) => postJson(byId.get(id)!, req)),
      did_you_mean: result.didYouMean,
    });
  });

  // POST /posts/classify {title, content} : topic ideas while writing.
  router.post('/classify', async (req, res) => {
    const body = parseWith(classifyBody, req.body);
    const scores = classify(body.title ?? null, body.content);
    const topic = scores.find((s) => (POST_TOPICS as readonly string[]).includes(s.id))?.id ?? null;
    res.json({
      topic,
      interests: scores.slice(0, 3).map((s) => {
        const interest = interestById(s.id)!;
        return { id: s.id, label: interest.label, icon: interest.icon, score: s.score };
      }),
    });
  });

  // POST /posts/similar {title, content} : "already asked?" while writing.
  router.post('/similar', async (req, res) => {
    const body = parseWith(classifyBody, req.body);
    const { rows } = await pool.query<PostRow>(
      `${POST_SELECT} WHERE ${visiblePostSql('$1')} ORDER BY p.created_at DESC LIMIT $2`,
      [req.user!.id, SEARCH_LIMIT],
    );
    const byId = new Map(rows.map((r) => [r.id, r]));
    const lexical = similarPosts(rows, body.title ?? null, body.content);
    // Meaning-based matches (Run 156): "center a div" finds "align an
    // element in the middle". Lexical results stay when the engine is off.
    const draft = `${body.title ?? ''}\n${body.content}`.trim();
    const semantic =
      assist && draft.split(/\s+/).length >= 3
        ? await assist.tryCall<{ items?: Array<{ id: string; score: number }> }>(
            '/similar',
            {
              query: draft,
              candidates: rows.slice(0, 300).map((r) => ({
                id: r.id,
                text: `${r.title ?? ''}\n${r.content}`.trim().slice(0, 600),
              })),
              limit: 5,
              threshold: 0.62,
            },
            4000,
          )
        : null;
    const best = new Map<string, number>();
    for (const h of lexical) best.set(h.id, h.score);
    for (const h of semantic?.items ?? []) {
      if (byId.has(h.id)) best.set(h.id, Math.max(best.get(h.id) ?? 0, Math.round(h.score * 100) / 100));
    }
    const hits = [...best.entries()]
      .map(([id, score]) => ({ id, score }))
      .sort((a, b) => b.score - a.score)
      .slice(0, 3);
    res.json({
      items: hits.map((h) => {
        const row = byId.get(h.id)!;
        const text = row.title ?? row.content.replace(/\s+/g, ' ');
        return {
          id: row.id,
          title: text.length > 120 ? `${text.slice(0, 117)}...` : text,
          comment_count: Number(row.comment_count),
          score: h.score,
        };
      }),
    });
  });

  // POST /posts/:postId/signals {kind, on}
  router.post('/:postId/signals', async (req, res) => {
    const postId = req.params.postId;
    if (!UUID_RE.test(postId)) throw notFound();
    const body = parseWith(signalBody, req.body);
    const me = req.user!.id;
    const exists = await pool.query('SELECT 1 FROM posts WHERE id = $1', [postId]);
    if (!exists.rows[0]) throw notFound();
    if (body.kind !== 'not_interested') {
      // With personalisation off, activity is not recorded at all.
      const settings = await pool.query('SELECT personalized FROM users WHERE id = $1', [me]);
      if (settings.rows[0]?.personalized === false) {
        res.status(204).end();
        return;
      }
    }
    if (body.on) {
      await pool.query(
        `INSERT INTO feed_events (user_id, post_id, kind) VALUES ($1, $2, $3)
         ON CONFLICT (user_id, post_id, kind) DO UPDATE SET created_at = now()`,
        [me, postId, body.kind],
      );
    } else {
      await pool.query(
        'DELETE FROM feed_events WHERE user_id = $1 AND post_id = $2 AND kind = $3',
        [me, postId, body.kind],
      );
    }
    res.status(204).end();
  });

  return router;
}
