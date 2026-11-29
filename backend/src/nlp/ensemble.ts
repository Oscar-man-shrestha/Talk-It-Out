/**
 * Rules + neural network, combined (Run 156).
 *
 * The weighted rules in postKind.ts are precise when they fire strongly;
 * the neural classifiers (pipeline nlp_engine, few-shot heads on
 * multilingual sentence embeddings) generalise to wording and languages
 * the rules never saw. Each label gets a weighted vote:
 *
 *   score(k) = 0.6 * p_network(k) + w * c_rules * [k = rules' label]
 *
 * with w = 0.4 (0.15 when the rules only fell back to "discussion"), and
 * the confidence is score(best) / total score. Toxicity from the network
 * is advisory: it adds a "caution" for the author, never a block or a
 * strike (those stay with the precise rules and upheld reports).
 */
import { KindGuess, POST_KIND_IDS } from './postKind';

export interface NeuralAnalysis {
  engine?: string;
  kind?: { id: string; confidence: number; scores?: Record<string, number> };
  topic?: { id: string; confidence: number; scores?: Record<string, number> };
  tone?: { id: string; confidence: number };
  toxicity?: { score: number; flag: string | null };
}

export interface MergedAnalysis {
  kind: string;
  confidence: number;
  topic: string | null;
  topicConfidence: number | null;
  tone: string | null;
  caution: string | null;
  engine: 'neural' | 'rules';
}

const TONES = new Set(['neutral', 'positive', 'frustrated', 'anxious']);

const CAUTIONS: Record<string, string> = {
  threat: 'This could read as a threat. Please rephrase it before posting.',
  identity_hate: 'This could read as an attack on a group of people. Please rephrase it.',
};
const DEFAULT_CAUTION = 'This may come across as hurtful. Try Rephrase to say it more kindly.';

function round(n: number): number {
  return Math.round(n * 100) / 100;
}

function vote(
  network: Record<string, number>,
  ruleLabel: string | null,
  ruleConfidence: number,
  ruleWeight: number,
  allowed: readonly string[],
): { label: string | null; confidence: number } {
  const scores = new Map<string, number>();
  for (const [label, p] of Object.entries(network)) {
    if (allowed.includes(label) && Number.isFinite(p)) scores.set(label, 0.6 * p);
  }
  if (ruleLabel && allowed.includes(ruleLabel)) {
    scores.set(ruleLabel, (scores.get(ruleLabel) ?? 0) + ruleWeight * ruleConfidence);
  }
  let best: string | null = null;
  let top = 0;
  let total = 0;
  for (const [label, s] of scores) {
    total += s;
    if (s > top) {
      top = s;
      best = label;
    }
  }
  return { label: best, confidence: total > 0 ? round(Math.min(0.99, top / total)) : 0 };
}

export function mergeAnalysis(
  rules: KindGuess,
  ruleTopic: string | null,
  neural: NeuralAnalysis | null,
  topics: readonly string[],
): MergedAnalysis {
  if (!neural || !neural.kind) {
    return {
      kind: rules.kind,
      confidence: rules.confidence,
      topic: ruleTopic,
      topicConfidence: ruleTopic ? 0.6 : null,
      tone: null,
      caution: null,
      engine: 'rules',
    };
  }
  const kindScores = neural.kind.scores ?? { [neural.kind.id]: neural.kind.confidence };
  const weakRules = rules.kind === 'discussion' && rules.confidence <= 0.5;
  const kind = vote(kindScores, rules.kind, rules.confidence, weakRules ? 0.15 : 0.4, POST_KIND_IDS);

  const topicScores = neural.topic?.scores ?? (neural.topic ? { [neural.topic.id]: neural.topic.confidence } : {});
  const topic = vote(topicScores, ruleTopic, 0.75, 0.4, topics);
  const keepTopic = topic.label !== null && (topic.confidence >= 0.35 || topic.label === ruleTopic);

  const tone = neural.tone && TONES.has(neural.tone.id) && neural.tone.confidence >= 0.55 ? neural.tone.id : null;
  const toxicity = neural.toxicity;
  const caution =
    toxicity && toxicity.score >= 0.5 ? (CAUTIONS[toxicity.flag ?? ''] ?? DEFAULT_CAUTION) : null;

  return {
    kind: kind.label ?? rules.kind,
    confidence: kind.label ? kind.confidence : rules.confidence,
    topic: keepTopic ? topic.label : ruleTopic,
    topicConfidence: keepTopic ? topic.confidence : ruleTopic ? 0.6 : null,
    tone,
    caution,
    engine: 'neural',
  };
}
