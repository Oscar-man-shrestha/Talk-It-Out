/**
 * The safety gate for everything people write in public or in groups
 * (Run 149, API.md 85). It runs before anything is stored:
 *
 *   - hate speech, threats, scams, spam, sexual solicitation and the
 *     promotion of harmful things (drugs, weapons, betting, exam leaks,
 *     fake certificates, account hacking) are refused AND earn a strike;
 *   - profanity and personal insults are refused without a strike, so the
 *     author can rephrase;
 *   - talk of self-harm is never refused: the author is shown support.
 *
 * Strikes add up to a suspension and then a ban (see ../strikes.ts).
 * Nothing here logs or stores the text: only the category of a violation.
 * The lexicon rules live in ./moderation.ts (shared with the worker).
 */
import { moderationFlags } from './moderation';

export type StrikeCategory =
  | 'hate_speech'
  | 'threat'
  | 'spam'
  | 'scam'
  | 'harmful_promotion'
  | 'sexual';

export type BlockReason = StrikeCategory | 'profanity' | 'abusive_language';

export interface SafetyVerdict {
  /** Null when the text may be posted. */
  block: BlockReason | null;
  /** True when the block also counts as a strike against the account. */
  strike: boolean;
  /** True when the text talks about self-harm: never blocked, show support. */
  selfHarm: boolean;
  /** A short, human message for the author. */
  message: string | null;
}

const LEET: Record<string, string> = { '0': 'o', '1': 'i', '3': 'e', '4': 'a', '5': 's', '7': 't', '@': 'a', $: 's' };

function norm(text: string): string {
  return text
    .normalize('NFKD')
    .replace(/[̀-ͯ]/g, '')
    .toLowerCase()
    .replace(/[013457@$](?=[a-z])|(?<=[a-z])[013457@$]/g, (c) => LEET[c] ?? c)
    .replace(/[\u200b-\u200d\ufeff]/g, '')
    .replace(/\s+/g, ' ');
}

// Scams: money or secrets asked for, or too-good-to-be-true offers.
const SCAM: RegExp[] = [
  /\b(share|send|tell|give)\b[^.!?\n]{0,25}\b(otp|upi pin|cvv|atm pin|password|card number)\b/,
  /\b(you have|you've|u have) won\b|\blottery (winner|prize)\b|\bclaim your (prize|reward|gift)\b/,
  /\b(registration|processing|security|joining|training) fee\b[^.!?\n]{0,40}\b(job|internship|offer|placement|selection)\b/,
  /\b(job|internship|offer|placement)\b[^.!?\n]{0,40}\b(registration|processing|security|joining|training) fee\b/,
  /\bpay\b[^.!?\n]{0,20}\b(to get|for) (a |the )?(job|internship|offer letter|placement)\b/,
  /\b(double|triple) your (money|investment)\b|\bguaranteed (returns?|profits?|income)\b/,
  /\b(earn|make) (rs\.?|₹|inr|\$)?\s?\d[\d,]*\s?(k|lakh|lakhs)?\s?(per|a|every) (day|week)\b[^.!?\n]{0,30}\b(from home|no investment|easy)\b/,
  /\b(crypto|bitcoin|usdt)\b[^.!?\n]{0,30}\b(giveaway|airdrop|doubl\w*|guaranteed)\b/,
];

// Spam: promotion that has nothing to do with a conversation.
const SPAM: RegExp[] = [
  /\b(buy|get)\b[^.!?\n]{0,15}\b(followers|likes|subscribers|views|reviews)\b[^.!?\n]{0,40}\b(cheap|price|dm|rs|inr|per|offer|now|contact|whatsapp|instant)\b/,
  /\bcheap\b[^.!?\n]{0,10}\b(followers|likes|subscribers|views|reviews)\b/,
  /\b(click (here|the link|this link)|link in (my )?bio|dm me for (price|details|offer)|limited offer|act now)\b/,
  /\b(work from home|part[- ]time job)\b[^.!?\n]{0,40}\b(earn|income|salary|daily payout)\b/,
  /\b(whatsapp|telegram|call|text|dm)\b[^.!?\n]{0,15}(\+?91[\s-]?)?[6-9]\d{9}\b[^.!?\n]{0,40}\b(earn|offer|price|discount|deal|join|course|money)\b/,
  /\b(use|apply) (my )?(referral|promo) code\b[^.!?\n]{0,30}\b(earn|cash|bonus|free)\b/,
];

// Promotion of harmful things: selling or offering, not discussing.
const OFFER = '(buy|sell|selling|available|order|deliver\\w*|supply|supplier|dm (me|for)|contact (me|for)|cheap|in stock|for sale|whatsapp)';
const HARMFUL_ITEMS =
  '(weed|ganja|charas|hash|cocaine|coke|mdma|molly|lsd|meth|heroin|brown sugar|xanax|tramadol|' +
  'codeine|drugs|pills without prescription|guns?|pistols?|katta|firearms?|ammo|ammunition|knives for fight)';
const HARMFUL: RegExp[] = [
  new RegExp(`\\b${OFFER}\\b[^.!?\\n]{0,30}\\b${HARMFUL_ITEMS}\\b`),
  new RegExp(`\\b${HARMFUL_ITEMS}\\b[^.!?\\n]{0,30}\\b${OFFER}\\b`),
  /\b(betting|satta|matka|casino|teen patti|rummy)\b[^.!?\n]{0,30}\b(tips|app|bonus|join|deposit|guaranteed|link|win)\b/,
  /\b(leaked|leak)\b[^.!?\n]{0,20}\b(question paper|exam paper|answer key|paper)\b[^.!?\n]{0,30}\b(available|buy|sell|dm|price|contact)\b/,
  /\b(fake|duplicate|backdated)\b[^.!?\n]{0,15}\b(degree|certificate|marksheet|experience letter|offer letter|id card)\b/,
  /\b(hack|hacking|crack)\b[^.!?\n]{0,25}\b(instagram|facebook|whatsapp|gmail|someone'?s|any) (account|id|password)\b/,
  /\b(how to|ways to|help me)\b[^.!?\n]{0,15}\b(make a bomb|build a bomb|poison (someone|him|her)|stalk (someone|her|him))\b/,
];

// Sexual solicitation or explicit content.
const SEXUAL: RegExp[] = [
  /\b(send|share|selling|sell)\b[^.!?\n]{0,15}\b(nudes?|nude pics|naked pics|sexy pics)\b/,
  /\b(sex chat|sexting|escort service|call girls?|hookup service|onlyfans link)\b/,
  /\b(porn|xxx)\b[^.!?\n]{0,20}\b(link|videos?|site|free|dm)\b/,
];

// An insult aimed at a person ("you are an idiot", "idiot guy"), not a
// feeling about oneself ("I feel stupid") or a thing ("a dumb bug").
const INSULT_WORDS =
  '(idiots?|morons?|stupid|dumb|dumbass|imbeciles?|retards?|losers?|clowns?|jerks?|scum|scumbags?|fools?|pigs?|donkeys?|ullu|bewakoof|pagal)';
const DIRECTED_INSULT: RegExp[] = [
  new RegExp(`\\b(you|u|ur|you're|youre|your|he|she|they|him|her|them|this (guy|girl|person)|these (guys|people)|everyone here)\\b[^.!?\\n]{0,15}\\b${INSULT_WORDS}\\b`),
  new RegExp(`\\b${INSULT_WORDS}\\b[^.!?\\n]{0,6}\\b(you|u|guy|girl|people|fellow|person|bro)\\b`),
  new RegExp(`^\\s*${INSULT_WORDS}\\s*[!.]*\\s*$`),
];

/** Links, repeated characters and shouting typical of spam. */
function looksLikeSpam(raw: string, t: string): boolean {
  const links = (raw.match(/https?:\/\/|www\.|bit\.ly|t\.me\//gi) ?? []).length;
  if (links >= 3) return true;
  if (/(.)\1{14,}/.test(t)) return true; // "!!!!!!!!!!!!!!!" or "aaaaaaaaaaaaaaa"
  const words = t.split(/\s+/).filter((w) => w.length > 2);
  if (words.length >= 12) {
    const counts = new Map<string, number>();
    for (const w of words) counts.set(w, (counts.get(w) ?? 0) + 1);
    const top = Math.max(...counts.values());
    if (top / words.length > 0.5) return true; // the same word over and over
  }
  return false;
}

const MESSAGES: Record<BlockReason, string> = {
  hate_speech:
    'This looks like hate speech. Talk It Out does not allow attacks on people for who they are.',
  threat: 'This looks like a threat. Threats are never allowed.',
  spam: 'This looks like spam or advertising.',
  scam: 'This looks like a scam (asking for money, codes or fees).',
  harmful_promotion:
    'Promoting drugs, weapons, betting, leaks, fake documents or hacking is not allowed.',
  sexual: 'Sexual content and solicitation are not allowed.',
  profanity: 'Please remove the bad words and try again.',
  abusive_language: 'Please describe the problem without insulting anyone, then try again.',
};

const SELF_HARM_SUPPORT =
  "If you are going through a hard time, you are not alone. In India you can call Tele-MANAS at 14416 any time, or your local emergency number.";

/** The verdict for one piece of text. Order: most serious first. */
export function checkSafety(text: string): SafetyVerdict {
  const t = norm(text);
  const flags = moderationFlags(text);
  const selfHarm = flags.includes('self_harm');
  const verdict = (block: BlockReason, strike: boolean): SafetyVerdict => ({
    block,
    strike,
    selfHarm,
    message: MESSAGES[block],
  });
  if (flags.includes('threat')) return verdict('threat', true);
  if (flags.includes('hate_speech')) return verdict('hate_speech', true);
  if (SCAM.some((r) => r.test(t))) return verdict('scam', true);
  if (HARMFUL.some((r) => r.test(t))) return verdict('harmful_promotion', true);
  if (SEXUAL.some((r) => r.test(t))) return verdict('sexual', true);
  if (SPAM.some((r) => r.test(t)) || looksLikeSpam(text, t)) return verdict('spam', true);
  if (flags.includes('abusive_language') && DIRECTED_INSULT.some((r) => r.test(t))) return verdict('abusive_language', false);
  if (flags.includes('profanity')) return verdict('profanity', false);
  return { block: null, strike: false, selfHarm, message: selfHarm ? SELF_HARM_SUPPORT : null };
}

export { SELF_HARM_SUPPORT };
