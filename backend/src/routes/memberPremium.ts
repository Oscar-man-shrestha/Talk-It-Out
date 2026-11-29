/**
 * Premium for every member (API.md 77-80; design doc
 * docs/superpowers/specs/2026-11-28-premium-for-everyone-design.md).
 *
 *   GET    /me/digest?hours=24        one summary across all your groups
 *   GET    /me/stats                  "Your voice": your own messages only
 *   POST   /groups/:groupId/messages/scheduled   schedule a message
 *   GET    /me/scheduled              your scheduled messages
 *   DELETE /me/scheduled/:id          cancel one
 *   POST   /groups/:groupId/messages/:messageId/remind   remind me later
 *   GET    /me/reminders              your upcoming reminders
 *   DELETE /me/reminders/:id          cancel one
 *
 * Privacy: everything here reads either what the group already sees
 * (published text, never who wrote an anonymous message) or the member's
 * own messages. A scheduled message becomes a normal pending message when
 * it is due: it is rewritten and waits for the controller like any other.
 */
import { Router } from 'express';
import { Pool } from 'pg';
import { z } from 'zod';
import { ApiError, forbidden, notFound, parseWith } from '../errors';
import { RequireAuth } from '../middleware/auth';
import { withTransaction } from '../db';
import { isPremium } from '../premium';
import { summarize } from '../nlp/summarize';

const UUID_RE = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
const requireUuid = (value: string | undefined) => {
  if (!value || !UUID_RE.test(value)) throw notFound();
  return value;
};

/** Scheduling more than this far ahead is refused. */
const MAX_AHEAD_DAYS = 30;
/** Per member, so the sweep stays cheap. */
const MAX_PENDING_SCHEDULED = 50;
const MAX_PENDING_REMINDERS = 100;

const premiumRequired = (what: string) =>
  new ApiError(402, 'premium_required', `${what} is a Premium feature.`);

async function requirePremium(pool: Pool, userId: string, what: string) {
  if (!(await isPremium(pool, userId))) throw premiumRequired(what);
}

async function roleIn(pool: Pool, groupId: string, userId: string): Promise<string | null> {
  const { rows } = await pool.query(
    'SELECT role FROM group_members WHERE group_id = $1 AND user_id = $2',
    [groupId, userId],
  );
  return rows[0]?.role ?? null;
}

function futureTime(label: string) {
  return z
    .string()
    .datetime({ offset: true, message: `Give ${label} as a date and time.` })
    .transform((s) => new Date(s))
    .refine((d) => d.getTime() > Date.now() + 30_000, `${label} must be in the future.`)
    .refine(
      (d) => d.getTime() < Date.now() + MAX_AHEAD_DAYS * 86_400_000,
      `${label} must be within ${MAX_AHEAD_DAYS} days.`,
    );
}

export function createMemberPremiumRouter(
  pool: Pool,
  requireAuth: RequireAuth,
  maxInputChars: number,
): { me: Router; groups: Router } {
  const me = Router();
  const groups = Router();
  me.use(requireAuth);
  groups.use(requireAuth);

  // --- Digest --------------------------------------------------------------
  me.get('/digest', async (req, res) => {
    const userId = req.user!.id;
    await requirePremium(pool, userId, 'The daily digest');
    const raw = Number(req.query.hours ?? 24);
    const hours = Number.isFinite(raw) ? Math.min(168, Math.max(1, Math.round(raw))) : 24;

    const { rows: myGroups } = await pool.query<{ id: string; agenda: string; role: string }>(
      `SELECT g.id, g.agenda, gm.role
         FROM group_members gm JOIN groups g ON g.id = gm.group_id
        WHERE gm.user_id = $1`,
      [userId],
    );
    const ids = myGroups.map((g) => g.id);
    const { rows: messages } = ids.length
      ? await pool.query<{ group_id: string; text: string; published_at: Date }>(
          `SELECT group_id, text, published_at FROM published_messages
            WHERE group_id = ANY($1::uuid[])
              AND published_at > now() - make_interval(hours => $2)
            ORDER BY published_at DESC
            LIMIT 600`,
          [ids, hours],
        )
      : { rows: [] };
    const { rows: waiting } = ids.length
      ? await pool.query<{ group_id: string; n: number }>(
          `SELECT group_id, count(*)::int AS n FROM raw_messages
            WHERE group_id = ANY($1::uuid[]) AND status = 'pending' AND NOT is_preview
            GROUP BY group_id`,
          [ids],
        )
      : { rows: [] };
    const { rows: mine } = await pool.query<{ status: string; n: number }>(
      `SELECT status, count(*)::int AS n FROM raw_messages
        WHERE author_id = $1 AND NOT is_preview
          AND (status = 'pending' OR decided_at > now() - make_interval(hours => $2))
        GROUP BY status`,
      [userId, hours],
    );
    const { rows: reminders } = await pool.query<{ n: number }>(
      `SELECT count(*)::int AS n FROM reminders
        WHERE user_id = $1 AND done_at IS NULL AND remind_at < now() + interval '24 hours'`,
      [userId],
    );

    const waitingBy = new Map(waiting.map((w) => [w.group_id, w.n]));
    const groupDigests = myGroups
      .map((g) => {
        const own = messages.filter((m) => m.group_id === g.id);
        const summary = summarize(own.map((m) => ({ text: m.text, at: m.published_at })));
        return {
          group_id: g.id,
          agenda: g.agenda,
          role: g.role,
          new_messages: own.length,
          // Only a controller is told how many wait for review.
          waiting_for_review: g.role === 'controller' ? (waitingBy.get(g.id) ?? 0) : null,
          highlights: summary.highlights.slice(0, 3),
          open_questions: summary.open_questions.slice(0, 2),
          key_topics: summary.key_topics.slice(0, 4),
          last_activity: own[0]?.published_at.toISOString() ?? null,
        };
      })
      .filter((g) => g.new_messages > 0 || (g.waiting_for_review ?? 0) > 0)
      .sort((a, b) => b.new_messages - a.new_messages);

    const count = (status: string) => mine.find((m) => m.status === status)?.n ?? 0;
    res.json({
      hours,
      generated_at: new Date().toISOString(),
      total_new_messages: messages.length,
      active_groups: groupDigests.length,
      to_review: groupDigests.reduce((sum, g) => sum + (g.waiting_for_review ?? 0), 0),
      my_messages: {
        pending: count('pending'),
        accepted: count('accepted'),
        rejected: count('rejected'),
      },
      reminders_due: reminders[0]?.n ?? 0,
      groups: groupDigests,
    });
  });

  // --- Your voice ----------------------------------------------------------
  me.get('/stats', async (req, res) => {
    const userId = req.user!.id;
    await requirePremium(pool, userId, 'Your voice');
    const { rows: totals } = await pool.query(
      `SELECT count(*)::int AS sent,
              count(*) FILTER (WHERE status = 'accepted')::int AS accepted,
              count(*) FILTER (WHERE status = 'rejected')::int AS rejected,
              count(*) FILTER (WHERE status = 'pending')::int AS pending,
              count(*) FILTER (WHERE is_anonymous)::int AS anonymous,
              percentile_cont(0.5) WITHIN GROUP (
                ORDER BY extract(epoch FROM decided_at - created_at) / 60)
                FILTER (WHERE decided_at IS NOT NULL) AS median_wait_minutes,
              avg(intent_preservation_score) FILTER (WHERE intent_preservation_score IS NOT NULL)
                AS meaning_kept
         FROM raw_messages
        WHERE author_id = $1 AND NOT is_preview`,
      [userId],
    );
    const { rows: weekly } = await pool.query<{ week: string; sent: number; accepted: number }>(
      `SELECT to_char(date_trunc('week', created_at AT TIME ZONE 'UTC'), 'YYYY-MM-DD') AS week,
              count(*)::int AS sent,
              count(*) FILTER (WHERE status = 'accepted')::int AS accepted
         FROM raw_messages
        WHERE author_id = $1 AND NOT is_preview AND created_at > now() - interval '8 weeks'
        GROUP BY 1 ORDER BY 1`,
      [userId],
    );
    const { rows: perGroup } = await pool.query(
      `SELECT r.group_id, g.agenda, count(*)::int AS sent,
              count(*) FILTER (WHERE r.status = 'accepted')::int AS accepted
         FROM raw_messages r JOIN groups g ON g.id = r.group_id
        WHERE r.author_id = $1 AND NOT r.is_preview
        GROUP BY r.group_id, g.agenda
        ORDER BY sent DESC
        LIMIT 8`,
      [userId],
    );
    const { rows: tone } = await pool.query(
      'SELECT rewrite_tone FROM user_profiles WHERE user_id = $1',
      [userId],
    );
    const t = totals[0];
    const decided = t.accepted + t.rejected;
    // Monday-start weeks, oldest first, with empty weeks filled in.
    const weeks: { week_start: string; sent: number; accepted: number }[] = [];
    const now = new Date();
    const monday = new Date(Date.UTC(now.getUTCFullYear(), now.getUTCMonth(), now.getUTCDate()));
    monday.setUTCDate(monday.getUTCDate() - ((monday.getUTCDay() + 6) % 7));
    for (let i = 7; i >= 0; i--) {
      const start = new Date(monday.getTime() - i * 7 * 86_400_000);
      const hit = weekly.find((w) => w.week === start.toISOString().slice(0, 10));
      weeks.push({ week_start: start.toISOString().slice(0, 10), sent: hit?.sent ?? 0, accepted: hit?.accepted ?? 0 });
    }
    res.json({
      sent: t.sent,
      accepted: t.accepted,
      rejected: t.rejected,
      pending: t.pending,
      anonymous: t.anonymous,
      acceptance_rate: decided ? Math.round((t.accepted / decided) * 100) / 100 : null,
      median_wait_minutes: t.median_wait_minutes === null ? null : Math.round(Number(t.median_wait_minutes)),
      meaning_kept: t.meaning_kept === null ? null : Math.round(Number(t.meaning_kept) * 100) / 100,
      rewrite_tone: tone[0]?.rewrite_tone ?? 'professional',
      weeks,
      groups: perGroup.map((g) => ({ group_id: g.group_id, agenda: g.agenda, sent: g.sent, accepted: g.accepted })),
    });
  });

  // --- Schedule send -------------------------------------------------------
  const scheduleSchema = z.object({
    text: z
      .string()
      .trim()
      .min(1, 'Write a message to schedule.')
      .max(maxInputChars, `Messages must be at most ${maxInputChars} characters.`),
    is_anonymous: z.boolean().default(false),
    send_at: futureTime('The send time'),
  });

  groups.post('/:groupId/messages/scheduled', async (req, res) => {
    const groupId = requireUuid(req.params.groupId);
    const userId = req.user!.id;
    const role = await roleIn(pool, groupId, userId);
    if (role === null) {
      const exists = await pool.query('SELECT 1 FROM groups WHERE id = $1', [groupId]);
      throw exists.rows[0] ? forbidden() : notFound();
    }
    if (role !== 'contributor') throw forbidden('Controllers review messages instead of sending them.');
    await requirePremium(pool, userId, 'Schedule send');
    const body = parseWith(scheduleSchema, req.body);
    const { rows: count } = await pool.query(
      `SELECT count(*)::int AS n FROM scheduled_messages WHERE author_id = $1 AND status = 'scheduled'`,
      [userId],
    );
    if (count[0].n >= MAX_PENDING_SCHEDULED) {
      throw new ApiError(429, 'too_many_scheduled', `You can have ${MAX_PENDING_SCHEDULED} scheduled messages at once.`);
    }
    const { rows } = await pool.query(
      `INSERT INTO scheduled_messages (group_id, author_id, text, is_anonymous, send_at)
       VALUES ($1, $2, $3, $4, $5)
       RETURNING id, group_id, text, is_anonymous, send_at, status, created_at`,
      [groupId, userId, body.text, body.is_anonymous, body.send_at],
    );
    res.status(201).json(scheduledJson(rows[0]));
  });

  me.get('/scheduled', async (req, res) => {
    const { rows } = await pool.query(
      `SELECT s.id, s.group_id, s.text, s.is_anonymous, s.send_at, s.status, s.created_at, g.agenda
         FROM scheduled_messages s JOIN groups g ON g.id = s.group_id
        WHERE s.author_id = $1 AND s.status = 'scheduled'
        ORDER BY s.send_at`,
      [req.user!.id],
    );
    res.json({ items: rows.map(scheduledJson) });
  });

  me.delete('/scheduled/:id', async (req, res) => {
    const id = requireUuid(req.params.id);
    const { rowCount } = await pool.query(
      `DELETE FROM scheduled_messages WHERE id = $1 AND author_id = $2 AND status = 'scheduled'`,
      [id, req.user!.id],
    );
    if (!rowCount) throw notFound();
    res.status(204).end();
  });

  // --- Reminders -----------------------------------------------------------
  const remindSchema = z.object({ remind_at: futureTime('The reminder time') });

  groups.post('/:groupId/messages/:messageId/remind', async (req, res) => {
    const groupId = requireUuid(req.params.groupId);
    const messageId = requireUuid(req.params.messageId);
    const userId = req.user!.id;
    if ((await roleIn(pool, groupId, userId)) === null) throw notFound();
    await requirePremium(pool, userId, 'Reminders');
    const body = parseWith(remindSchema, req.body);
    const msg = await pool.query('SELECT 1 FROM published_messages WHERE id = $1 AND group_id = $2', [
      messageId,
      groupId,
    ]);
    if (!msg.rows[0]) throw notFound();
    const { rows: count } = await pool.query(
      'SELECT count(*)::int AS n FROM reminders WHERE user_id = $1 AND done_at IS NULL',
      [userId],
    );
    if (count[0].n >= MAX_PENDING_REMINDERS) {
      throw new ApiError(429, 'too_many_reminders', `You can have ${MAX_PENDING_REMINDERS} reminders at once.`);
    }
    // One reminder per message: setting it again moves it.
    const { rows } = await pool.query(
      `INSERT INTO reminders (user_id, group_id, published_message_id, remind_at)
       VALUES ($1, $2, $3, $4)
       ON CONFLICT (user_id, published_message_id)
       DO UPDATE SET remind_at = EXCLUDED.remind_at, done_at = NULL
       RETURNING id, group_id, published_message_id, remind_at`,
      [userId, groupId, messageId, body.remind_at],
    );
    res.status(201).json(reminderJson(rows[0]));
  });

  me.get('/reminders', async (req, res) => {
    const { rows } = await pool.query(
      `SELECT r.id, r.group_id, r.published_message_id, r.remind_at, p.text, g.agenda
         FROM reminders r
         JOIN published_messages p ON p.id = r.published_message_id
         JOIN groups g ON g.id = r.group_id
         JOIN group_members gm ON gm.group_id = r.group_id AND gm.user_id = r.user_id
        WHERE r.user_id = $1 AND r.done_at IS NULL
        ORDER BY r.remind_at`,
      [req.user!.id],
    );
    res.json({ items: rows.map(reminderJson) });
  });

  me.delete('/reminders/:id', async (req, res) => {
    const id = requireUuid(req.params.id);
    const { rowCount } = await pool.query('DELETE FROM reminders WHERE id = $1 AND user_id = $2', [
      id,
      req.user!.id,
    ]);
    if (!rowCount) throw notFound();
    res.status(204).end();
  });

  return { me, groups };
}

function scheduledJson(row: Record<string, unknown>) {
  return {
    id: row.id,
    group_id: row.group_id,
    group_agenda: row.agenda ?? null,
    text: row.text,
    is_anonymous: row.is_anonymous,
    send_at: (row.send_at as Date).toISOString(),
    status: row.status,
  };
}

function reminderJson(row: Record<string, unknown>) {
  return {
    id: row.id,
    group_id: row.group_id,
    group_agenda: row.agenda ?? null,
    message_id: row.published_message_id,
    // Published text only: what the whole group already sees.
    text: row.text ?? null,
    remind_at: (row.remind_at as Date).toISOString(),
  };
}

/**
 * Sends due scheduled messages and fires due reminders. Safe to run from
 * several processes at once (SKIP LOCKED). Returns what it did.
 */
export async function runMemberPremiumSweep(pool: Pool): Promise<{ sent: number; reminded: number }> {
  let sent = 0;
  let reminded = 0;
  await withTransaction(pool, async (client) => {
    const { rows: due } = await client.query(
      `SELECT s.id, s.group_id, s.author_id, s.text, s.is_anonymous,
              (SELECT role FROM group_members gm
                WHERE gm.group_id = s.group_id AND gm.user_id = s.author_id) AS role
         FROM scheduled_messages s
        WHERE s.status = 'scheduled' AND s.send_at <= now()
        ORDER BY s.send_at
        LIMIT 50
        FOR UPDATE SKIP LOCKED`,
    );
    for (const s of due) {
      if (s.role !== 'contributor') {
        // Left the group or became its controller: never sent.
        await client.query(`UPDATE scheduled_messages SET status = 'failed' WHERE id = $1`, [s.id]);
        continue;
      }
      const { rows } = await client.query(
        `INSERT INTO raw_messages (group_id, author_id, original_text, is_anonymous)
         VALUES ($1, $2, $3, $4) RETURNING id`,
        [s.group_id, s.author_id, s.text, s.is_anonymous],
      );
      await client.query(`INSERT INTO jobs (kind, raw_message_id) VALUES ('process_raw_message', $1)`, [
        rows[0].id,
      ]);
      await client.query(
        `INSERT INTO notifications (recipient_id, type, ref_id, group_id)
         SELECT controller_id, 'message_pending_review', $2, id FROM groups WHERE id = $1`,
        [s.group_id, rows[0].id],
      );
      await client.query(
        `INSERT INTO notifications (recipient_id, type, ref_id, group_id)
         VALUES ($1, 'scheduled_sent', $2, $3)`,
        [s.author_id, rows[0].id, s.group_id],
      );
      await client.query(
        `UPDATE scheduled_messages SET status = 'sent', sent_message_id = $2 WHERE id = $1`,
        [s.id, rows[0].id],
      );
      sent++;
    }
  });
  await withTransaction(pool, async (client) => {
    const { rows: due } = await client.query(
      `SELECT r.id, r.user_id, r.group_id, r.published_message_id
         FROM reminders r
        WHERE r.done_at IS NULL AND r.remind_at <= now()
        LIMIT 100
        FOR UPDATE SKIP LOCKED`,
    );
    for (const r of due) {
      const member = await client.query(
        'SELECT 1 FROM group_members WHERE group_id = $1 AND user_id = $2',
        [r.group_id, r.user_id],
      );
      if (member.rows[0]) {
        await client.query(
          `INSERT INTO notifications (recipient_id, type, ref_id, group_id)
           VALUES ($1, 'reminder', $2, $3)`,
          [r.user_id, r.published_message_id, r.group_id],
        );
        reminded++;
      }
      await client.query('UPDATE reminders SET done_at = now() WHERE id = $1', [r.id]);
    }
  });
  return { sent, reminded };
}

/** Runs the sweep every few seconds. Returns a stop function. */
export function startMemberPremiumLoop(pool: Pool, everyMs = 30_000): () => void {
  const run = () => {
    runMemberPremiumSweep(pool).catch((err) => {
      console.error('[premium-sweep] failed:', err instanceof Error ? err.message : err);
    });
  };
  const timer = setInterval(run, everyMs);
  timer.unref();
  return () => clearInterval(timer);
}
