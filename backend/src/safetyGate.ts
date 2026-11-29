/**
 * The one place routes call before storing what someone wrote (Run 149,
 * API.md 85). Refused text never reaches the database; serious violations
 * are recorded as a strike (category only) before the 422 goes back.
 */
import { Pool } from 'pg';
import { ApiError } from './errors';
import { checkSafety } from './nlp/safety';
import { outcomeNote, recordStrike, StrikeSource } from './strikes';

export async function safetyGate(
  pool: Pool,
  userId: string,
  source: StrikeSource,
  ...texts: Array<string | null | undefined>
): Promise<void> {
  const text = texts.filter((t): t is string => typeof t === 'string' && t.trim().length > 0).join('\n');
  if (!text) return;
  const verdict = checkSafety(text);
  if (!verdict.block) return;
  // Group messages are rewritten for tone and reviewed by the controller,
  // so rude words are left to the rewrite there. Hate, threats, scams,
  // spam and harmful content are refused everywhere.
  const rude = verdict.block === 'profanity' || verdict.block === 'abusive_language';
  if (rude && source === 'message') return;
  let note = '';
  if (verdict.strike && verdict.block !== 'profanity' && verdict.block !== 'abusive_language') {
    const outcome = await recordStrike(pool, userId, verdict.block, source);
    note = ` Your account has received a strike.${outcomeNote(outcome)}`;
  }
  throw new ApiError(422, 'content_blocked', `${verdict.message}${note}`);
}
