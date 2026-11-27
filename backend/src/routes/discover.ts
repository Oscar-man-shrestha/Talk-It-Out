/**
 * Find people (Run 145, API.md 84):
 *
 *   GET /users/discover?q=&branch=&tech=ml,nlp&limit=
 *
 * Ranks other members for the caller: the same branch (field of study)
 * first, then the requested technologies, then shared interests, activity
 * and Premium. Technologies are matched with synonyms ("ml" also finds
 * "machine learning", "scikit-learn"…) across a member's skills, headline,
 * bio, job titles, field of study, own-words interests and public post
 * titles. Every result says why it was shown. Blocked people never appear.
 */
import { Request, Router } from 'express';
import { Pool } from 'pg';
import { z } from 'zod';
import { SEED_HANDLE } from '../seedQuestions';
import { parseWith } from '../errors';
import { RequireAuth } from '../middleware/auth';
import { mediaUrl } from './profiles';

/** Branches (fields of study) with the words that identify them. */
export const BRANCHES: { id: string; label: string; words: string[] }[] = [
  { id: 'cse', label: 'Computer Science', words: ['computer science', 'cse', 'computer engineering', 'software engineering', 'comp sci', 'cs'] },
  { id: 'it', label: 'Information Technology', words: ['information technology', 'it', 'information systems'] },
  { id: 'aids', label: 'AI & Data Science', words: ['artificial intelligence', 'data science', 'ai&ds', 'ai & ds', 'aiml', 'ai ml', 'machine learning', 'ai and data science'] },
  { id: 'ece', label: 'Electronics & Communication', words: ['electronics and communication', 'ece', 'electronics', 'telecommunication', 'communication engineering'] },
  { id: 'eee', label: 'Electrical', words: ['electrical', 'eee', 'electrical and electronics'] },
  { id: 'mech', label: 'Mechanical', words: ['mechanical', 'mech', 'automobile'] },
  { id: 'civil', label: 'Civil', words: ['civil'] },
  { id: 'chem', label: 'Chemical', words: ['chemical', 'chemistry'] },
  { id: 'bio', label: 'Biotechnology', words: ['biotechnology', 'biotech', 'biomedical', 'bioinformatics'] },
  { id: 'design', label: 'Design', words: ['design', 'ux', 'ui', 'interaction design'] },
  { id: 'business', label: 'Business & Management', words: ['business', 'management', 'mba', 'bba', 'commerce', 'finance', 'economics'] },
  { id: 'math', label: 'Mathematics & Statistics', words: ['mathematics', 'maths', 'math', 'statistics'] },
  { id: 'physics', label: 'Physics', words: ['physics'] },
];

/** Technologies to filter by, with synonyms. */
export const TECH: { id: string; label: string; words: string[] }[] = [
  { id: 'ml', label: 'Machine Learning', words: ['machine learning', 'ml', 'scikit', 'sklearn', 'xgboost', 'random forest', 'regression', 'classification'] },
  { id: 'dl', label: 'Deep Learning', words: ['deep learning', 'dl', 'neural network', 'pytorch', 'tensorflow', 'keras', 'cnn', 'rnn', 'lstm'] },
  { id: 'nlp', label: 'NLP', words: ['nlp', 'natural language', 'transformers', 'llm', 'language model', 'bert', 'gpt', 'text mining', 'hugging face', 'huggingface'] },
  { id: 'genai', label: 'Generative AI', words: ['generative ai', 'genai', 'llm', 'rag', 'prompt engineering', 'langchain', 'diffusion', 'agents'] },
  { id: 'cv', label: 'Computer Vision', words: ['computer vision', 'opencv', 'image processing', 'yolo', 'object detection', 'cv'] },
  { id: 'ds', label: 'Data Science', words: ['data science', 'data analysis', 'data analytics', 'pandas', 'numpy', 'statistics', 'tableau', 'power bi', 'sql'] },
  { id: 'web', label: 'Web Development', words: ['web', 'react', 'javascript', 'typescript', 'node', 'next.js', 'nextjs', 'html', 'css', 'frontend', 'backend', 'full stack', 'fullstack', 'django', 'express'] },
  { id: 'mobile', label: 'Mobile Apps', words: ['android', 'ios', 'flutter', 'kotlin', 'swift', 'react native', 'mobile'] },
  { id: 'cloud', label: 'Cloud & DevOps', words: ['aws', 'azure', 'gcp', 'google cloud', 'docker', 'kubernetes', 'devops', 'cloud', 'terraform', 'ci/cd'] },
  { id: 'security', label: 'Cybersecurity', words: ['security', 'cybersecurity', 'cyber security', 'pentest', 'ethical hacking', 'ctf'] },
  { id: 'dsa', label: 'DSA & CP', words: ['dsa', 'data structures', 'algorithms', 'competitive programming', 'leetcode', 'codeforces', 'codechef'] },
  { id: 'iot', label: 'IoT & Embedded', words: ['iot', 'embedded', 'arduino', 'raspberry pi', 'microcontroller', 'vlsi', 'robotics'] },
  { id: 'blockchain', label: 'Blockchain', words: ['blockchain', 'web3', 'solidity', 'ethereum', 'smart contract'] },
  { id: 'uiux', label: 'UI/UX Design', words: ['ui/ux', 'ux', 'ui design', 'figma', 'product design', 'user research'] },
];

const TECH_IDS = TECH.map((t) => t.id);
const BRANCH_IDS = BRANCHES.map((b) => b.id);

function has(text: string, word: string): boolean {
  // Whole word or phrase, so "ml" does not match "html".
  const escaped = word.replace(/[.*+?^${}()|[\]\\]/g, '\\$&');
  return new RegExp(`(^|[^a-z0-9])${escaped}($|[^a-z0-9])`).test(text);
}

/** The branch a field of study (or degree) belongs to, if any. */
export function branchOf(...texts: (string | null | undefined)[]): string | null {
  const text = texts.filter(Boolean).join(' ').toLowerCase();
  if (!text.trim()) return null;
  for (const b of BRANCHES) {
    if (b.words.some((w) => has(text, w))) return b.id;
  }
  return null;
}

/** Technology ids that appear in a member's text. */
export function techOf(text: string): string[] {
  const lower = text.toLowerCase();
  return TECH.filter((t) => t.words.some((w) => has(lower, w))).map((t) => t.id);
}

const query = z.object({
  q: z.string().trim().max(60).optional(),
  branch: z.enum(['', 'mine', ...BRANCH_IDS] as [string, ...string[]]).optional(),
  tech: z
    .string()
    .optional()
    .transform((s) => (s ? s.split(',').map((x) => x.trim()).filter((x) => TECH_IDS.includes(x)) : [])),
  near: z
    .enum(['1', 'true', '0', 'false', ''])
    .optional()
    .transform((v) => v === '1' || v === 'true'),
  limit: z.coerce.number().int().min(1).max(50).default(30),
});

/** "Bangalore, India" and "bengaluru" both give a comparable city key. */
export function cityOf(location: string | null | undefined): string | null {
  const first = (location ?? '').split(',')[0].trim().toLowerCase();
  if (!first) return null;
  const aliases: Record<string, string> = {
    bengaluru: 'bangalore',
    bombay: 'mumbai',
    madras: 'chennai',
    calcutta: 'kolkata',
    gurgaon: 'gurugram',
    'new delhi': 'delhi',
  };
  return aliases[first] ?? first;
}

interface Row {
  id: string;
  name: string;
  username: string;
  username_chosen: boolean;
  headline: string | null;
  bio: string | null;
  location: string | null;
  skills: string[] | null;
  avatar_media_id: string | null;
  fields: string | null;
  school: string | null;
  jobs: string | null;
  custom: string | null;
  post_titles: string | null;
  post_count: number;
  interests: string[] | null;
  premium: boolean;
}

export function createDiscoverRouter(pool: Pool, requireAuth: RequireAuth): Router {
  const router = Router();
  router.use(requireAuth);

  router.get('/discover', async (req: Request, res) => {
    const params = parseWith(query, req.query);
    const me = req.user!.id;
    const { rows } = await pool.query<Row>(
      `SELECT u.id, u.name, u.username, u.username_chosen,
              p.headline, p.bio, p.location, p.skills, p.avatar_media_id,
              (SELECT string_agg(e.field_of_study || ' ' || e.degree, ' ; ' ORDER BY coalesce(e.end_year, 9999) DESC)
                 FROM user_educations e WHERE e.user_id = u.id) AS fields,
              (SELECT e.school FROM user_educations e WHERE e.user_id = u.id
                ORDER BY coalesce(e.end_year, 9999) DESC LIMIT 1) AS school,
              (SELECT string_agg(x.title, ' ; ') FROM user_experiences x WHERE x.user_id = u.id) AS jobs,
              (SELECT string_agg(c.phrase, ' ; ') FROM user_custom_interests c WHERE c.user_id = u.id) AS custom,
              (SELECT string_agg(coalesce(t.title, left(t.content, 80)), ' ; ')
                 FROM (SELECT title, content FROM posts WHERE author_id = u.id
                        ORDER BY created_at DESC LIMIT 20) t) AS post_titles,
              (SELECT count(*)::int FROM posts WHERE author_id = u.id) AS post_count,
              (SELECT array_agg(i.interest) FROM user_interests i WHERE i.user_id = u.id) AS interests,
              EXISTS (SELECT 1 FROM subscriptions s WHERE s.user_id = u.id
                        AND s.status IN ('active', 'grace', 'cancelled')
                        AND (s.expires_at IS NULL OR s.expires_at > now())) AS premium
       FROM users u
       LEFT JOIN user_profiles p ON p.user_id = u.id
       WHERE u.id <> $1
         AND u.username <> $2 -- the starter-questions account is not a person
         AND NOT EXISTS (SELECT 1 FROM user_blocks b
                          WHERE (b.blocker_id = $1 AND b.blocked_id = u.id)
                             OR (b.blocker_id = u.id AND b.blocked_id = $1))
       LIMIT 2000`,
      [me, SEED_HANDLE],
    );
    const mine = await pool.query<{
      fields: string | null;
      interests: string[] | null;
      skills: string[] | null;
      location: string | null;
      school: string | null;
    }>(
      `SELECT (SELECT string_agg(e.field_of_study || ' ' || e.degree, ' ; ' ORDER BY coalesce(e.end_year, 9999) DESC)
                 FROM user_educations e WHERE e.user_id = $1) AS fields,
              (SELECT location FROM user_profiles WHERE user_id = $1) AS location,
              (SELECT e.school FROM user_educations e WHERE e.user_id = $1
                ORDER BY coalesce(e.end_year, 9999) DESC LIMIT 1) AS school,
              (SELECT array_agg(interest) FROM user_interests WHERE user_id = $1) AS interests,
              (SELECT skills FROM user_profiles WHERE user_id = $1) AS skills`,
      [me],
    );
    const myBranch = branchOf(mine.rows[0]?.fields);
    const myInterests = new Set(mine.rows[0]?.interests ?? []);
    const myTech = new Set(techOf((mine.rows[0]?.skills ?? []).join(' ; ')));
    const myCity = cityOf(mine.rows[0]?.location);
    const mySchool = (mine.rows[0]?.school ?? '').trim().toLowerCase() || null;
    const wantBranch = params.branch === 'mine' ? myBranch : params.branch || null;
    const q = (params.q ?? '').toLowerCase().replace(/^@+/, '');

    const scored = rows
      .map((r) => {
        const branch = branchOf(r.fields);
        const text = [
          (r.skills ?? []).join(' ; '), r.headline, r.bio, r.jobs, r.fields, r.custom, r.post_titles,
        ].filter(Boolean).join(' ; ');
        const tech = techOf(text);
        const wanted = params.tech.filter((t) => tech.includes(t));
        const shared = (r.interests ?? []).filter((i) => myInterests.has(i)).length;
        const nameHit = q
          ? r.name.toLowerCase().includes(q) ||
            (r.username_chosen && r.username.toLowerCase().includes(q)) ||
            text.toLowerCase().includes(q)
          : true;
        let score = 0;
        const reasons: string[] = [];
        if (myBranch && branch === myBranch) {
          score += 5;
          reasons.push(`Same branch: ${BRANCHES.find((b) => b.id === branch)!.label}`);
        }
        const near = myCity !== null && cityOf(r.location) === myCity;
        if (near) {
          score += 2;
          reasons.push(`Near you: ${(r.location ?? '').split(',')[0].trim()}`);
        }
        if (mySchool && (r.school ?? '').trim().toLowerCase() === mySchool) {
          score += 2;
          reasons.push('Same college');
        }
        score += 3 * wanted.length;
        if (wanted.length) reasons.push(wanted.map((t) => TECH.find((x) => x.id === t)!.label).join(', '));
        const commonTech = tech.filter((t) => myTech.has(t)).length;
        score += commonTech;
        if (!wanted.length && commonTech) reasons.push(`${commonTech} skill${commonTech > 1 ? 's' : ''} in common`);
        score += Math.min(shared, 4) * 0.5;
        score += Math.log1p(r.post_count) * 0.5;
        if (r.premium) score += 0.5;
        return { r, branch, tech, wanted, score, reasons, nameHit, near };
      })
      .filter((x) => x.nameHit)
      .filter((x) => !params.near || x.near)
      .filter((x) => !wantBranch || x.branch === wantBranch)
      .filter((x) => params.tech.length === 0 || x.wanted.length === params.tech.length)
      .sort((a, b) => b.score - a.score || a.r.name.localeCompare(b.r.name))
      .slice(0, params.limit);

    res.json({
      my_branch: myBranch,
      my_city: myCity ? (mine.rows[0]?.location ?? '').split(',')[0].trim() : null,
      branches: BRANCHES.map(({ id, label }) => ({ id, label })),
      tech: TECH.map(({ id, label }) => ({ id, label })),
      items: scored.map(({ r, branch, tech, reasons, near }) => ({
        id: r.id,
        name: r.name,
        handle: r.username_chosen ? r.username : null,
        headline: r.headline ?? '',
        avatar_url: mediaUrl(req, r.avatar_media_id),
        premium: r.premium,
        branch,
        branch_label: BRANCHES.find((b) => b.id === branch)?.label ?? null,
        school: r.school,
        location: r.location ?? '',
        skills: (r.skills ?? []).slice(0, 6),
        tech: tech.map((t) => TECH.find((x) => x.id === t)!.label).slice(0, 5),
        post_count: r.post_count,
        near,
        reason: reasons.join(' · ') || null,
      })),
    });
  });

  return router;
}
