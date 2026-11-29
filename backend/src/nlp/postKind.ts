/**
 * Auto-labels for public posts (Run 148, rebuilt in Run 149).
 *
 * Instead of "first pattern wins", every label scores the whole text:
 * phrases carry weights, a phrase in the title counts more, and the label
 * with the highest score wins when it is clearly ahead. The result comes
 * with a confidence (0-1) so the app can say "Suggested: Doubt" and the
 * author can change it. The same scoring suggests a topic.
 *
 * Migration 033 labelled older posts with the earlier, simpler rules.
 */
import { fold } from './text';

export const POST_KIND_IDS = [
  'discussion', 'doubt', 'help', 'collab', 'work',
  'resource', 'feedback', 'event', 'idea', 'other',
] as const;
export type PostKindId = (typeof POST_KIND_IDS)[number];

type Rule = [RegExp, number];

/** Weighted signals per label. Higher weight = stronger evidence. */
const KIND_RULES: Record<Exclude<PostKindId, 'discussion' | 'other'>, Rule[]> = {
  work: [
    [/\b(we('| a)re hiring|hiring|now hiring)\b/, 4],
    [/\b(internships?|full[- ]time (role|job|position)|job (opening|offer|role|posting)s?|vacanc(y|ies))\b/, 3],
    [/\b(apply (now|here|by|before)|last date to apply|ctc|stipend|lpa|salary|package)\b/, 2.5],
    [/\b(referrals?|refer me|openings?|freelance|gigs?|placements?|recruit(er|ing|ment))\b/, 2],
    [/\b(resume|interview|offer letter|job hunt|career switch)\b/, 1],
  ],
  collab: [
    [/\b(looking for (a |an |some(one|body)|people|partners?|members?|teammates?|co-?founders?)|team ?up|join (my|our) (team|project))\b/, 4],
    [/\b(collab(orat(e|ion|ors?))?|co-?founders?|teammates?|hackathon team)\b/, 3],
    [/\b(hackathons?|side project|open source contributors?|build together|partner up)\b/, 2],
    [/\b(anyone interested|who wants to|let'?s build)\b/, 1.5],
  ],
  help: [
    [/\b(please help|need (urgent )?help|help me|stuck (on|with|at)|can'?t figure out|struggling with)\b/, 4],
    [/\b(not working|doesn'?t work|throws? (an )?error|getting (an |this )?error|crash(es|ing)?|bug|exception|failed to)\b/, 3],
    [/\b(urgent|asap|need (advice|guidance|support)|any(one)? (help|suggestions?))\b/, 2],
    [/\b(errors?|failing|fails|broken|crash(es|ed)?)\b/, 3],
    [/\b(fix|debug|issue|problem|trouble)\b/, 1],
  ],
  doubt: [
    [/^\s*(how|what|why|when|which|where|who|whom|is|are|does|do|can|could|should|would|will|any)\b[^.!\n]{3,}\?/m, 3],
    [/\b(doubt|confused (about|by)|difference between|what does .{1,30} mean|explain|meaning of|i don'?t understand|clarify)\b/, 3],
    // Asking for a recommendation is a doubt, not sharing a resource.
    [/\b(best|recommend\w*|suggest\w*|which (one )?is better|any (good )?(course|book|resource|tutorial)s?)\b[^.!\n]*\?/, 3],
    [/\?/, 1.5],
  ],
  resource: [
    [/\b(sharing|here (is|are)|check out|free (course|resources?|ebook|book|notes|roadmap)|cheat ?sheet|roadmap|notes for|study material)\b/, 3],
    [/\b(github\.com|youtube\.com|youtu\.be|playlist|tutorial|course|documentation|docs|blog post|article)\b/, 1.5],
    [/\b(useful|helpful) (links?|resources?|tools?)\b/, 2.5],
  ],
  feedback: [
    [/\b(review my|feedback on|rate my|roast my|critique|thoughts on my|what do you think (of|about) my)\b/, 4],
    [/\b(my (resume|cv|portfolio|project|app|website|design|pitch|startup idea))\b/, 1.5],
    [/\b(suggestions? (on|for) (my|improving))\b/, 2.5],
  ],
  event: [
    [/\b(webinar|workshop|meetup|meet-up|conference|fest|seminar|bootcamp|info session|live session|tech talk)\b/, 3],
    [/\b(register (now|here)|registrations? (open|close)|rsvp|join us (on|at)|venue|tickets?)\b/, 2.5],
    [/\b(on (mon|tues|wednes|thurs|fri|satur|sun)day|tomorrow at|\d{1,2}(:\d{2})? ?(am|pm)|this weekend)\b/, 1.5],
  ],
  idea: [
    [/\b(what if|i have an idea|idea:|proposal|wouldn'?t it be (cool|great|nice)|we should (build|have|make)|feature request)\b/, 3.5],
    [/\b(startup idea|app idea|imagine (if|a))\b/, 3],
    [/\b(brainstorm|concept)\b/, 1],
  ],
};

export interface KindGuess {
  kind: PostKindId;
  confidence: number;
}

function score(rules: Rule[], title: string, body: string): number {
  let total = 0;
  for (const [re, w] of rules) {
    if (re.test(title)) total += w * 1.5;
    else if (re.test(body)) total += w;
  }
  return total;
}

/** The best label with a 0-1 confidence. Discussion when nothing stands out. */
export function classifyKind(title: string | null | undefined, content: string): KindGuess {
  const t = fold(title ?? '').toLowerCase();
  const b = fold(content).toLowerCase();
  const scored = (Object.keys(KIND_RULES) as Array<keyof typeof KIND_RULES>)
    .map((k) => ({ kind: k as PostKindId, s: score(KIND_RULES[k], t, b) }))
    .sort((x, y) => y.s - x.s);
  const [best, second] = scored;
  if (!best || best.s < 1.5) return { kind: 'discussion', confidence: 0.5 };
  // A plain question mark should not beat a stronger, specific label.
  const margin = best.s - (second?.s ?? 0);
  const confidence = Math.max(0.35, Math.min(0.98, 0.4 + best.s / 12 + margin / 10));
  return { kind: best.kind, confidence: Math.round(confidence * 100) / 100 };
}

/** Kept for callers from Run 148. */
export function guessKind(title: string | null | undefined, content: string): PostKindId {
  return classifyKind(title, content).kind;
}

const TOPIC_RULES: Record<string, RegExp> = {
  ai_ml: /\b(machine learning|deep learning|\bml\b|\bai\b|llms?|nlp|neural|pytorch|tensorflow|transformers?|computer vision|data science|genai|chatgpt|rag)\b/,
  career: /\b(internships?|jobs?|placements?|resume|cv|interview|career|offer|hiring|ctc|lpa|referral)\b/,
  academics: /\b(exams?|semester|syllabus|gate|jee|cgpa|gpa|assignment|lecture|professor|marks|backlog|university|college course)\b/,
  projects: /\b(projects?|hackathons?|side project|portfolio|github|open source|capstone)\b/,
  startups: /\b(startups?|founders?|funding|investors?|pitch|mvp|saas|bootstrapp\w*|revenue)\b/,
  design: /\b(ui|ux|figma|design(er|ing)?|typography|prototype|wireframe)\b/,
  engineering: /\b(code|coding|programming|backend|frontend|api|database|flutter|react|python|java|javascript|devops|cloud|aws|bug|algorithm|dsa)\b/,
  campus: /\b(campus|hostel|canteen|fest|club|seniors?|juniors?|freshers?|college life)\b/,
  wellbeing: /\b(stress(ed)?|anxiety|burn ?out|mental health|lonely|motivation|sleep|overwhelmed|wellbeing)\b/,
  compensation: /\b(salary|pay|equity|stipend|compensation|raise|bonus)\b/,
  leadership: /\b(manager|leadership|lead(ing)? a team|exec(utive)?|mentor(ing)?)\b/,
  workplace_policy: /\b(policy|remote work|work from home|leave policy|hr|workplace)\b/,
  culture: /\b(culture|ethics?|diversity|inclusion|values)\b/,
  safety: /\b(psychological safety|speak up|harass\w*|toxic)\b/,
};

/** The most likely topic id, or null when nothing matches. */
export function guessTopic(title: string | null | undefined, content: string): string | null {
  const t = fold(`${title ?? ''} ${title ?? ''} ${content}`).toLowerCase();
  let best: string | null = null;
  let bestCount = 0;
  for (const [topic, re] of Object.entries(TOPIC_RULES)) {
    const count = (t.match(new RegExp(re.source, 'g')) ?? []).length;
    if (count > bestCount) {
      best = topic;
      bestCount = count;
    }
  }
  return best;
}
