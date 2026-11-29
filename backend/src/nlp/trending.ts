/**
 * Trending in the feed (Run 156): the topics and key phrases rising this
 * week, like X's and Threads' trending lists.
 *
 * Burst detection over word n-grams: a phrase's weekly document frequency
 * (each post counts once, weighted a little by engagement) is compared with
 * its rate over the three weeks before. Score:
 *
 *   burst = (recent + 1) / (baseline_per_week + 1) * ln(1 + recent)
 *
 * so a phrase new this week beats one that is always there, and more posts
 * beat fewer. Unigrams and bigrams of non-stop words are candidates; a
 * word is dropped when a bigram containing it explains most of its posts.
 * Phrases the safety rules would block never trend.
 */
import { checkSafety } from './safety';
import { fold, isStopWord } from './text';

export interface TrendDoc {
  title: string | null;
  content: string;
  topic: string | null;
  createdAt: Date;
  /** Likes plus answers, for a small boost. */
  engagement: number;
  /** Who wrote it: a trend needs at least two people. */
  authorId?: string;
}

export interface PhraseTrend {
  text: string;
  posts: number;
  score: number;
}

export interface TopicTrend {
  id: string;
  posts: number;
  /** This week's posts against the weekly average of the 3 weeks before. */
  change: number;
}

const DAY = 24 * 60 * 60 * 1000;
const GENERIC = new Set(
  `help need want know think good best new use using please thanks thank time year years
  people work day days week weeks month months make made getting going best way tips idea
  guys bro yaar hai kya nahi`.split(/\s+/),
);

function isContent(w: string): boolean {
  return w.length >= 3 && !/^\d+$/.test(w) && !isStopWord(w) && !GENERIC.has(w);
}

/** Words and truly adjacent word pairs (no stop word removed between them,
 *  so "keep our team calm" never yields "keep team"). */
function phrasesOf(doc: TrendDoc): Set<string> {
  const out = new Set<string>();
  for (const part of [doc.title ?? '', doc.content]) {
    // Sentence breaks split pairs too.
    for (const sentence of fold(part).split(/[.!?\n;:,()]+/)) {
      const ws = sentence.split(/[^a-z0-9+#]+/).filter(Boolean);
      ws.forEach((w, i) => {
        if (!isContent(w)) return;
        out.add(w);
        const next = ws[i + 1];
        if (next && next !== w && isContent(next)) out.add(`${w} ${next}`);
      });
    }
  }
  return out;
}

function sameText(doc: TrendDoc): string {
  return fold(`${doc.title ?? ''} ${doc.content}`).replace(/[^a-z0-9]+/g, ' ').trim();
}

export function trendingPhrases(docs: TrendDoc[], now: Date, limit = 8): PhraseTrend[] {
  const recent = new Map<string, number>();
  const recentDocs = new Map<string, Set<number>>();
  const authors = new Map<string, Set<string>>();
  const base = new Map<string, number>();
  const seen = new Set<string>();
  docs.forEach((doc, index) => {
    const age = now.getTime() - doc.createdAt.getTime();
    if (age < 0 || age > 28 * DAY) return;
    // The same text posted again counts once.
    const key = sameText(doc);
    if (seen.has(key)) return;
    seen.add(key);
    const weight = 1 + Math.min(1, Math.log1p(doc.engagement) / 5);
    for (const p of phrasesOf(doc)) {
      if (age <= 7 * DAY) {
        recent.set(p, (recent.get(p) ?? 0) + weight);
        if (!recentDocs.has(p)) recentDocs.set(p, new Set());
        recentDocs.get(p)!.add(index);
        if (!authors.has(p)) authors.set(p, new Set());
        authors.get(p)!.add(doc.authorId ?? `post-${index}`);
      } else {
        base.set(p, (base.get(p) ?? 0) + 1);
      }
    }
  });
  const scored: Array<PhraseTrend & { docs: Set<number> }> = [];
  for (const [text, r] of recent) {
    const docsWith = recentDocs.get(text) ?? new Set<number>();
    const posts = docsWith.size;
    // A trend is something at least two people talk about.
    if (posts < 2 || (authors.get(text)?.size ?? 0) < 2) continue;
    const perWeek = (base.get(text) ?? 0) / 3;
    const score = ((r + 1) / (perWeek + 1)) * Math.log1p(r);
    scored.push({ text, posts, score: Math.round(score * 100) / 100, docs: docsWith });
  }
  scored.sort((a, b) => b.score - a.score || b.posts - a.posts || a.text.localeCompare(b.text));
  // Phrases from (nearly) the same posts are one story, shown once, as
  // its most specific phrase; a word mostly covered by a kept phrase adds
  // nothing.
  const jaccard = (a: Set<number>, b: Set<number>) => {
    let shared = 0;
    for (const d of a) if (b.has(d)) shared++;
    return shared / (a.size + b.size - shared);
  };
  const kept: Array<PhraseTrend & { docs: Set<number> }> = [];
  for (const item of scored) {
    if (checkSafety(item.text).block) continue;
    const words = item.text.split(' ');
    const story = kept.findIndex((k) => jaccard(k.docs, item.docs) >= 0.75);
    if (story >= 0) {
      const k = kept[story];
      if (words.length > 1 && !k.text.includes(' ') && words.includes(k.text)) kept[story] = item;
      continue;
    }
    const covered =
      words.length === 1 &&
      kept.some((k) => k.text.split(' ').includes(item.text) && k.posts >= item.posts * 0.6);
    if (covered) continue;
    kept.push(item);
    if (kept.length >= limit) break;
  }
  return kept.slice(0, limit).map(({ text, posts, score }) => ({ text, posts, score }));
}

export function trendingTopics(docs: TrendDoc[], now: Date, topics: readonly string[]): TopicTrend[] {
  const recent = new Map<string, number>();
  const base = new Map<string, number>();
  for (const doc of docs) {
    if (!doc.topic || !topics.includes(doc.topic) || doc.topic === 'other') continue;
    const age = now.getTime() - doc.createdAt.getTime();
    if (age < 0 || age > 28 * DAY) continue;
    const into = age <= 7 * DAY ? recent : base;
    into.set(doc.topic, (into.get(doc.topic) ?? 0) + 1);
  }
  return [...recent.entries()]
    .map(([id, posts]) => {
      const perWeek = (base.get(id) ?? 0) / 3;
      return { id, posts, change: Math.round(((posts + 1) / (perWeek + 1)) * 100) / 100 };
    })
    .sort((a, b) => b.posts * b.change - a.posts * a.change || a.id.localeCompare(b.id))
    .slice(0, 6);
}
