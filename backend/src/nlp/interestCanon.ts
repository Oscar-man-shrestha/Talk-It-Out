/**
 * Own-words interests that mean the same thing are merged (Run 148):
 * "cars", "Cars", "car" and the typo "crs" all become one interest, so
 * that when many people type it, it shows up as a popular interest
 * others can pick.
 *
 * Rules, kept conservative so different interests never merge:
 *   - case, spacing, punctuation and plurals never matter ("Cars!" = "car");
 *   - a typo merges only with a phrase that starts with the same letter;
 *   - short words (4 letters or fewer, after plurals) merge only on a
 *     single missing or extra letter ("crs" = "cars"), never a changed
 *     letter, so "cat" and "car" stay apart;
 *   - 5 to 8 letters allow one edit; longer phrases allow two;
 *   - a phrase that matches a built-in interest becomes that interest.
 */
import { editDistance } from './fuzzy';
import { fold } from './text';

/** How many people must share an own-words interest before others see it. */
export const POPULAR_MIN_USERS = 3;

function singular(word: string): string {
  if (word.length > 4 && word.endsWith('ies')) return `${word.slice(0, -3)}y`;
  if (word.length > 4 && /(ss|x|ch|sh)es$/.test(word)) return word.slice(0, -2);
  if (word.length > 3 && word.endsWith('s') && !word.endsWith('ss')) return word.slice(0, -1);
  return word;
}

/** The comparison key: folded, lower case, words singular, one space apart. */
export function interestKey(phrase: string): string {
  return fold(phrase)
    .toLowerCase()
    .replace(/[^a-z0-9+#. ]+/g, ' ')
    .split(/\s+/)
    .filter(Boolean)
    .map(singular)
    .join(' ');
}

/** Like interestKey but plurals kept: "cars" stays "cars". */
export function rawKey(phrase: string): string {
  return fold(phrase)
    .toLowerCase()
    .replace(/[^a-z0-9+#. ]+/g, ' ')
    .split(/\s+/)
    .filter(Boolean)
    .join(' ');
}

/**
 * Same interest, comparing both with and without plurals, so "crs" meets
 * "cars" (one missing letter) even though "cars" folds to "car".
 */
export function samePhrase(a: string, b: string): boolean {
  return sameInterest(interestKey(a), interestKey(b)) || sameInterest(rawKey(a), rawKey(b));
}

/** True when `a` and `b` are the same interest with a small typo. */
export function sameInterest(a: string, b: string): boolean {
  if (a === b) return a.length > 0;
  if (a.length === 0 || b.length === 0 || a[0] !== b[0]) return false;
  const shorter = Math.min(a.length, b.length);
  const d = editDistance(a, b);
  if (shorter <= 4) return d === 1 && a.length !== b.length;
  if (shorter <= 8) return d <= 1;
  return d <= 2;
}

/** A neat label for a brand-new phrase: first letter upper case. */
export function tidyLabel(phrase: string): string {
  const clean = phrase.trim().replace(/\s+/g, ' ');
  return clean.charAt(0).toUpperCase() + clean.slice(1);
}

export interface KnownInterest {
  label: string;
  users: number;
}

/**
 * The existing interest this phrase means, if any: the one with the most
 * people, then the closest spelling. Null when it is new.
 */
export function matchKnown(phrase: string, known: KnownInterest[]): KnownInterest | null {
  if (!interestKey(phrase)) return null;
  let best: { k: KnownInterest; d: number } | null = null;
  for (const k of known) {
    if (!samePhrase(phrase, k.label)) continue;
    const d = editDistance(rawKey(phrase), rawKey(k.label));
    if (!best || k.users > best.k.users || (k.users === best.k.users && d < best.d)) {
      best = { k, d };
    }
  }
  return best?.k ?? null;
}

/**
 * Which spelling should name a merged group: the one more people use;
 * on a tie the longer one, since a typo usually drops a letter.
 */
export function betterLabel(a: KnownInterest, b: KnownInterest): KnownInterest {
  if (a.users !== b.users) return a.users > b.users ? a : b;
  return rawKey(a.label).length >= rawKey(b.label).length ? a : b;
}
