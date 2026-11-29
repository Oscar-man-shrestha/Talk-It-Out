/**
 * Premium Labs (Run 149, API.md 89): features being built, in early
 * access for Premium members, and ideas members suggest and vote on, like
 * a public roadmap. Everyone can see the board; Premium members vote and
 * suggest. Suggestions pass the same safety gate as posts.
 */
import { Router } from 'express';
import { Pool } from 'pg';
import { z } from 'zod';
import { ApiError, notFound, parseWith } from '../errors';
import { RequireAuth } from '../middleware/auth';
import { isPremium } from '../premium';
import { safetyGate } from '../safetyGate';

const UUID_RE = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;

const ideaSchema = z.object({
  title: z.string().trim().min(4, 'Give your idea a short title.').max(80, 'Keep the title under 80 characters.'),
  detail: z.string().trim().max(500, 'Keep the details under 500 characters.').default(''),
});

export function createLabsRouter(pool: Pool, requireAuth: RequireAuth): Router {
  const router = Router();
  router.use(requireAuth);

  async function requirePremium(userId: string) {
    if (!(await isPremium(pool, userId))) {
      throw new ApiError(403, 'premium_required', 'Voting and suggesting ideas are part of Premium Labs.');
    }
  }

  router.get('/ideas', async (req, res) => {
    const { rows } = await pool.query(
      `SELECT i.id, i.title, i.detail, i.status, i.created_at,
              (SELECT count(*)::int FROM feature_votes v WHERE v.idea_id = i.id) AS votes,
              EXISTS (SELECT 1 FROM feature_votes v WHERE v.idea_id = i.id AND v.user_id = $1) AS voted,
              i.author_id = $1 AS mine
       FROM feature_ideas i
       ORDER BY CASE i.status WHEN 'in_labs' THEN 0 WHEN 'planned' THEN 1 WHEN 'idea' THEN 2 ELSE 3 END,
                votes DESC, i.created_at DESC
       LIMIT 100`,
      [req.user!.id],
    );
    res.json({
      premium: await isPremium(pool, req.user!.id),
      items: rows.map((r) => ({
        id: r.id,
        title: r.title,
        detail: r.detail,
        status: r.status,
        votes: r.votes,
        voted: r.voted,
        mine: r.mine === true,
        created_at: new Date(r.created_at).toISOString(),
      })),
    });
  });

  router.post('/ideas', async (req, res) => {
    await requirePremium(req.user!.id);
    const body = parseWith(ideaSchema, req.body);
    await safetyGate(pool, req.user!.id, 'post', body.title, body.detail);
    const { rows: mine } = await pool.query<{ n: number }>(
      `SELECT count(*)::int AS n FROM feature_ideas WHERE author_id = $1 AND created_at > now() - interval '1 day'`,
      [req.user!.id],
    );
    if (mine[0].n >= 3) throw new ApiError(429, 'rate_limited', 'You can suggest 3 ideas a day.');
    const { rows } = await pool.query(
      `INSERT INTO feature_ideas (author_id, title, detail) VALUES ($1, $2, $3)
       RETURNING id, title, detail, status, created_at`,
      [req.user!.id, body.title, body.detail],
    );
    await pool.query('INSERT INTO feature_votes (idea_id, user_id) VALUES ($1, $2)', [rows[0].id, req.user!.id]);
    const r = rows[0];
    res.status(201).json({
      id: r.id, title: r.title, detail: r.detail, status: r.status,
      votes: 1, voted: true, mine: true, created_at: new Date(r.created_at).toISOString(),
    });
  });

  router.post('/ideas/:id/vote', async (req, res) => {
    if (!UUID_RE.test(req.params.id)) throw notFound();
    await requirePremium(req.user!.id);
    const exists = await pool.query('SELECT 1 FROM feature_ideas WHERE id = $1', [req.params.id]);
    if (!exists.rows[0]) throw notFound();
    await pool.query(
      'INSERT INTO feature_votes (idea_id, user_id) VALUES ($1, $2) ON CONFLICT DO NOTHING',
      [req.params.id, req.user!.id],
    );
    res.status(204).end();
  });

  router.delete('/ideas/:id/vote', async (req, res) => {
    if (!UUID_RE.test(req.params.id)) throw notFound();
    await pool.query('DELETE FROM feature_votes WHERE idea_id = $1 AND user_id = $2', [req.params.id, req.user!.id]);
    res.status(204).end();
  });

  return router;
}
