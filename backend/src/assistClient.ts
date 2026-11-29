/**
 * JSON calls to the local assist service (Run 156): neural post analysis,
 * meaning-based search and writing help (rephrase, translate, summarise).
 *
 * The models live in pipeline/talkitout_pipeline (assist_server.py); the
 * backend only relays with the pipeline key and turns failures into calm,
 * specific messages. Nothing is logged: no drafts, posts or answers.
 */
import { ApiError } from './errors';

export interface AssistClient {
  /** The answer, or an ApiError with a human-readable message. */
  call<T = Record<string, unknown>>(path: string, body: unknown, timeoutMs: number): Promise<T>;
  /** The answer, or null when the service is off, slow or unsure (optional help). */
  tryCall<T = Record<string, unknown>>(path: string, body: unknown, timeoutMs: number): Promise<T | null>;
}

const MESSAGES: Record<string, string> = {
  meaning_changed: "We couldn't find a better wording that keeps your meaning. Try again, or edit it yourself.",
  unsafe_output: "We couldn't find a better wording that keeps your meaning. Try again, or edit it yourself.",
  model_output: 'That did not work. Please try again.',
  too_long: 'That is too long for this. Shorten it a little and try again.',
  empty: 'Write something first.',
  too_few_answers: 'A summary needs at least two answers.',
};

export function createAssistClient(opts: {
  assistUrl: string;
  pipelineApiKey: string;
  fetchImpl?: typeof fetch;
}): AssistClient {
  const doFetch = opts.fetchImpl ?? fetch;

  async function call<T>(path: string, body: unknown, timeoutMs: number): Promise<T> {
    if (!opts.assistUrl || !opts.pipelineApiKey) {
      throw new ApiError(503, 'assist_off', 'This is not set up on the server yet.');
    }
    let res: Awaited<ReturnType<typeof fetch>>;
    try {
      res = await doFetch(`${opts.assistUrl}${path}`, {
        method: 'POST',
        headers: { 'X-Pipeline-Key': opts.pipelineApiKey, 'Content-Type': 'application/json' },
        body: JSON.stringify(body),
        signal: AbortSignal.timeout(timeoutMs),
      });
    } catch {
      throw new ApiError(503, 'assist_unavailable', 'The writing helper is busy right now. Try again in a moment.');
    }
    const json = (await res.json().catch(() => ({}))) as Record<string, unknown>;
    if (res.ok) return json as T;
    const code = (json.error as { code?: string } | undefined)?.code ?? 'assist_failed';
    if (res.status === 503 || code === 'engine_unavailable' || code === 'assist_off' || code === 'model_busy') {
      throw new ApiError(503, 'assist_unavailable', 'The writing helper is busy right now. Try again in a moment.');
    }
    throw new ApiError(res.status === 413 ? 413 : 422, code, MESSAGES[code] ?? 'That did not work. Please try again.');
  }

  return {
    call,
    async tryCall<T>(path: string, body: unknown, timeoutMs: number): Promise<T | null> {
      try {
        return await call<T>(path, body, timeoutMs);
      } catch {
        return null;
      }
    },
  };
}

/** A small in-memory cache for answers that are slow to make (LRU). */
export class AnswerCache<V> {
  private readonly map = new Map<string, V>();

  constructor(private readonly max = 500) {}

  get(key: string): V | undefined {
    const value = this.map.get(key);
    if (value !== undefined) {
      this.map.delete(key);
      this.map.set(key, value);
    }
    return value;
  }

  set(key: string, value: V): void {
    this.map.delete(key);
    this.map.set(key, value);
    while (this.map.size > this.max) {
      const oldest = this.map.keys().next().value as string;
      this.map.delete(oldest);
    }
  }
}

/** Per-member limits, so one account cannot tie up the local models. */
export class Throttle {
  private readonly usage = new Map<string, number[]>();

  constructor(private readonly max: number, private readonly windowMs: number) {}

  take(key: string): void {
    const now = Date.now();
    const recent = (this.usage.get(key) ?? []).filter((t) => now - t < this.windowMs);
    if (recent.length >= this.max) {
      throw new ApiError(429, 'rate_limited', 'Too many in a short time. Try again in a few minutes.');
    }
    recent.push(now);
    this.usage.set(key, recent);
  }
}
