/**
 * Voice typing and resume reading (API.md 81), free for every member.
 *
 *   POST /me/transcribe?language=en|hi|...|auto&hints=kn,en   multipart "file": audio, max 10 MB
 *        -> 200 {text, language, detected, seconds}
 *   POST /me/resume                           multipart "file": PDF or DOCX, max 5 MB
 *        -> 200 {headline, bio, location, skills, experiences, educations}
 *
 * The backend only relays the bytes to the local assist service (pipeline/
 * talkitout_pipeline/assist_server.py) with the pipeline key; it keeps no
 * NLP logic. Nothing is stored or logged: no audio, transcript, resume or
 * text read from it. The resume answer is a suggestion the member reviews
 * before anything is saved to their profile.
 */
import { Request, Response, Router } from 'express';
import multer from 'multer';
import { ApiError } from '../errors';
import { RequireAuth } from '../middleware/auth';

export const MAX_AUDIO_BYTES = 10 * 1024 * 1024;
export const MAX_RESUME_BYTES = 5 * 1024 * 1024;

/** Simple per-member limits so one account cannot tie up the local models. */
const LIMITS = {
  transcribe: { max: 40, windowMs: 10 * 60 * 1000 },
  resume: { max: 6, windowMs: 60 * 60 * 1000 },
} as const;

function readFile(req: Request, res: Response, maxBytes: number, what: string) {
  const upload = multer({
    storage: multer.memoryStorage(),
    limits: { fileSize: maxBytes, files: 1, fields: 0 },
  });
  return new Promise<Express.Multer.File>((resolve, reject) => {
    upload.single('file')(req, res, (err: unknown) => {
      if (err instanceof multer.MulterError && err.code === 'LIMIT_FILE_SIZE') {
        reject(new ApiError(413, 'file_too_large', `${what} must be ${maxBytes / (1024 * 1024)} MB or smaller.`));
        return;
      }
      if (err || !req.file || req.file.size === 0) {
        reject(new ApiError(422, 'validation', `Upload one ${what.toLowerCase()} in the "file" field.`));
        return;
      }
      resolve(req.file);
    });
  });
}

function isResume(buf: Buffer): boolean {
  const pdf = buf.subarray(0, 5).toString('latin1') === '%PDF-';
  const zip = buf[0] === 0x50 && buf[1] === 0x4b; // DOCX is a zip
  return pdf || zip;
}

export function createAssistRouter(
  requireAuth: RequireAuth,
  opts: { assistUrl: string; pipelineApiKey: string; fetchImpl?: typeof fetch },
): Router {
  const router = Router();
  router.use(requireAuth);
  const doFetch = opts.fetchImpl ?? fetch;
  const usage = new Map<string, number[]>();

  function throttle(kind: keyof typeof LIMITS, userId: string) {
    const { max, windowMs } = LIMITS[kind];
    const key = `${kind}:${userId}`;
    const now = Date.now();
    const recent = (usage.get(key) ?? []).filter((t) => now - t < windowMs);
    if (recent.length >= max) {
      throw new ApiError(429, 'rate_limited', 'Too many in a short time. Try again in a few minutes.');
    }
    recent.push(now);
    usage.set(key, recent);
  }

  async function relay(path: string, body: Buffer, timeoutMs: number) {
    if (!opts.assistUrl || !opts.pipelineApiKey) {
      throw new ApiError(503, 'assist_off', 'This is not set up on the server yet.');
    }
    let res: Awaited<ReturnType<typeof fetch>>;
    try {
      res = await doFetch(`${opts.assistUrl}${path}`, {
        method: 'POST',
        headers: { 'X-Pipeline-Key': opts.pipelineApiKey, 'Content-Type': 'application/octet-stream' },
        body: new Uint8Array(body),
        signal: AbortSignal.timeout(timeoutMs),
      });
    } catch {
      throw new ApiError(503, 'assist_unavailable', 'The voice and resume helper is not running. Try again in a moment.');
    }
    const json = (await res.json().catch(() => ({}))) as Record<string, unknown>;
    if (res.ok) return json;
    const code = (json.error as { code?: string } | undefined)?.code ?? 'assist_failed';
    const messages: Record<string, string> = {
      unsupported_file: 'Upload a PDF or Word (.docx) resume.',
      no_text: 'We could not find text in that file. Scanned resumes are not supported yet; try a PDF exported from Word or Google Docs.',
      model_output: 'We could not read that resume. Try again, or fill your profile by hand.',
      file_too_large: 'That file is too large.',
    };
    throw new ApiError(res.status === 413 ? 413 : 422, code, messages[code] ?? 'That did not work. Please try again.');
  }

  router.post('/transcribe', async (req, res) => {
    throttle('transcribe', req.user!.id);
    const file = await readFile(req, res, MAX_AUDIO_BYTES, 'Recording');
    const lang = String(req.query.language ?? 'auto');
    const language = /^(en|hi|ta|te|bn|mr|kn|ml|ne|auto)$/.test(lang) ? lang : 'auto';
    // Languages this person used before, most recent first (Run 154): they
    // steer auto-detection between close neighbours (Kannada and Tamil...).
    const hints = String(req.query.hints ?? '')
      .split(',')
      .filter((h) => /^(en|hi|ta|te|bn|mr|kn|ml|ne)$/.test(h))
      .slice(0, 3)
      .join(',');
    const out = await relay(
      `/transcribe?language=${language}${hints ? `&hints=${hints}` : ''}`,
      file.buffer,
      120_000,
    );
    res.json({
      text: typeof out.text === 'string' ? out.text : '',
      language: typeof out.language === 'string' ? out.language : null,
      detected: out.detected === true,
      seconds: typeof out.seconds === 'number' ? out.seconds : null,
    });
  });

  router.post('/resume', async (req, res) => {
    throttle('resume', req.user!.id);
    const file = await readFile(req, res, MAX_RESUME_BYTES, 'Resume');
    if (!isResume(file.buffer)) {
      throw new ApiError(415, 'unsupported_media_type', 'Upload a PDF or Word (.docx) resume.');
    }
    const out = await relay('/resume', file.buffer, 240_000);
    res.json({
      headline: out.headline ?? '',
      bio: out.bio ?? '',
      location: out.location ?? '',
      skills: Array.isArray(out.skills) ? out.skills : [],
      experiences: Array.isArray(out.experiences) ? out.experiences : [],
      educations: Array.isArray(out.educations) ? out.educations : [],
    });
  });

  return router;
}
