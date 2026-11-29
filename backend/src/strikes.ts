/**
 * Strikes, suspensions and bans (Run 149, API.md 85).
 *
 * Every serious violation the safety gate refuses (hate speech, threats,
 * scams, spam, sexual solicitation, promotion of harmful things) and every
 * piece of content the community reports enough times earns a strike.
 * Points over the last 90 days decide what happens:
 *
 *   serious violation = 3 points, spam or community reports = 2 points
 *   3+ points  -> suspended for 24 hours
 *   6+ points  -> suspended for 7 days
 *   9+ points  -> banned for good
 *
 * So one hate-speech attempt suspends the account for a day, a second for
 * a week, and a third bans it. A strike stores only its category and
 * where it happened, never the text.
 */
import { Pool, PoolClient } from 'pg';
import { ApiError } from './errors';
import type { StrikeCategory } from './nlp/safety';

type Db = Pool | PoolClient;

export type StrikeSource = 'post' | 'comment' | 'message' | 'profile' | 'reports';

export const STRIKE_WINDOW_DAYS = 90;
export const SUSPEND_DAY_POINTS = 3;
export const SUSPEND_WEEK_POINTS = 6;
export const BAN_POINTS = 9;

/** Distinct reports on one post, comment or account that earn a strike. */
export const REPORTS_FOR_STRIKE = 5;

export function pointsFor(category: StrikeCategory | 'reported'): number {
  return category === 'spam' || category === 'reported' ? 2 : 3;
}

export interface StrikeOutcome {
  points: number;
  action: 'warning' | 'suspended_day' | 'suspended_week' | 'banned';
}

/** Records a strike and applies the suspension or ban it leads to. */
export async function recordStrike(
  db: Db,
  userId: string,
  category: StrikeCategory | 'reported',
  source: StrikeSource,
): Promise<StrikeOutcome> {
  await db.query('INSERT INTO user_strikes (user_id, category, source) VALUES ($1, $2, $3)', [
    userId,
    category,
    source,
  ]);
  const { rows } = await db.query<{ category: string }>(
    `SELECT category FROM user_strikes
     WHERE user_id = $1 AND created_at > now() - make_interval(days => $2)`,
    [userId, STRIKE_WINDOW_DAYS],
  );
  const points = rows.reduce((sum, r) => sum + pointsFor(r.category as StrikeCategory), 0);
  if (points >= BAN_POINTS) {
    await db.query(
      `UPDATE users SET banned_at = COALESCE(banned_at, now()), ban_reason = $2,
              token_version = token_version + 1
       WHERE id = $1`,
      [userId, category],
    );
    await db.query('DELETE FROM refresh_tokens WHERE user_id = $1', [userId]).catch(() => undefined);
    return { points, action: 'banned' };
  }
  const days = points >= SUSPEND_WEEK_POINTS ? 7 : points >= SUSPEND_DAY_POINTS ? 1 : 0;
  if (days > 0) {
    await db.query(
      `UPDATE users SET suspended_until = GREATEST(COALESCE(suspended_until, now()), now() + make_interval(days => $2))
       WHERE id = $1`,
      [userId, days],
    );
    return { points, action: days === 7 ? 'suspended_week' : 'suspended_day' };
  }
  return { points, action: 'warning' };
}

/**
 * Gives the author of reported content a strike once, when it reaches
 * REPORTS_FOR_STRIKE distinct reports.
 */
export async function strikeIfReportedEnough(
  db: Db,
  authorId: string | null,
  reportCount: number,
): Promise<void> {
  if (!authorId || reportCount !== REPORTS_FOR_STRIKE) return;
  await recordStrike(db, authorId, 'reported', 'reports');
}

export interface AccountStanding {
  banned_at: Date | null;
  suspended_until: Date | null;
}

/** Throws 403 when the account is banned or suspended right now. */
export function assertInGoodStanding(user: AccountStanding): void {
  if (user.banned_at) {
    throw new ApiError(
      403,
      'account_banned',
      'This account has been banned for breaking the community rules (hate speech, spam, scams or harmful content).',
    );
  }
  if (user.suspended_until && user.suspended_until.getTime() > Date.now()) {
    const until = user.suspended_until.toISOString().slice(0, 16).replace('T', ' ');
    throw new ApiError(
      403,
      'account_suspended',
      `This account is suspended until ${until} UTC for breaking the community rules.`,
    );
  }
}

/** The message shown with a refusal that also suspended or banned. */
export function outcomeNote(outcome: StrikeOutcome): string {
  switch (outcome.action) {
    case 'banned':
      return ' Your account is now banned.';
    case 'suspended_week':
      return ' Your account is suspended for 7 days.';
    case 'suspended_day':
      return ' Your account is suspended for 24 hours.';
    default:
      return ' More strikes will suspend and then ban your account.';
  }
}
