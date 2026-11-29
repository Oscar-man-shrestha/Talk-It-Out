import { describe, expect, it } from 'vitest';
import { checkSafety } from '../src/nlp/safety';
import { classifyKind, guessTopic } from '../src/nlp/postKind';
import { pointsFor } from '../src/strikes';

describe('safety gate (Run 149)', () => {
  it('refuses hate speech and threats with a strike', () => {
    expect(checkSafety('All muslims are terrorists').block).toBe('hate_speech');
    expect(checkSafety('women cannot code, stop trying').block).toBe('hate_speech');
    expect(checkSafety("I'll kill you after class").block).toBe('threat');
    expect(checkSafety('All muslims are terrorists').strike).toBe(true);
  });

  it('refuses scams, spam, harmful promotion and sexual content', () => {
    expect(checkSafety('Internship offer! Pay a registration fee of 2000 to confirm your internship').block).toBe('scam');
    expect(checkSafety('Share your OTP with me to claim the prize').block).toBe('scam');
    expect(checkSafety('Buy 10k instagram followers cheap, DM me for price').block).toBe('spam');
    expect(checkSafety('Weed available, DM me, delivery on campus').block).toBe('harmful_promotion');
    expect(checkSafety('GATE leaked question paper available, contact me').block).toBe('harmful_promotion');
    expect(checkSafety('Fake degree certificate in 2 days').block).toBe('harmful_promotion');
    expect(checkSafety('send nudes').block).toBe('sexual');
    expect(checkSafety('https://a.co https://b.co https://c.co').block).toBe('spam');
  });

  it('refuses bad words and insults at people, without a strike', () => {
    const swear = checkSafety('this shit is annoying');
    expect(swear.block).toBe('profanity');
    expect(swear.strike).toBe(false);
    expect(checkSafety('you are an idiot').block).toBe('abusive_language');
  });

  it('allows ordinary talk, self-talk and discussion of the topics', () => {
    expect(checkSafety('I feel stupid, my code keeps failing').block).toBeNull();
    expect(checkSafety('How do I report a scam internship offer?').block).toBeNull();
    expect(checkSafety('Is it ethical to buy followers for a startup? Asking for research').block).toBeNull();
    expect(checkSafety('Any tips for the GATE exam?').block).toBeNull();
    expect(checkSafety('The dashboard is useless and slow').block).toBeNull();
  });

  it('never refuses talk of self-harm, and offers support', () => {
    const v = checkSafety('Sometimes I want to die because of exam stress');
    expect(v.block).toBeNull();
    expect(v.selfHarm).toBe(true);
    expect(v.message).toContain('14416');
  });

  it('weights serious strikes more than spam', () => {
    expect(pointsFor('hate_speech')).toBe(3);
    expect(pointsFor('spam')).toBe(2);
  });
});

describe('auto labels and topics (Run 149)', () => {
  const cases: Array<[string, string, string]> = [
    ['What is the difference between TCP and UDP?', '', 'doubt'],
    ['Getting a null pointer error in my Flutter app', 'Please help, stuck since morning', 'help'],
    ['We are hiring interns', 'Stipend 20k, apply by Friday', 'work'],
    ['Looking for teammates for a hackathon', 'Need a designer and a backend dev', 'collab'],
    ['Free DSA roadmap and notes', 'Sharing my notes, check out this playlist', 'resource'],
    ['Review my resume', 'Please give feedback on my resume for SDE roles', 'feedback'],
    ['AI workshop this Saturday', 'Register now, venue is the main hall at 10 am', 'event'],
    ['App idea: shared study timers', 'What if groups could study together with a timer', 'idea'],
    ['Best course for deep learning?', 'I know some PyTorch', 'doubt'],
    ['Which is better for DSA, C++ or Java?', '', 'doubt'],
    ['Thoughts after my first week', 'The campus is lovely and people are kind', 'discussion'],
  ];
  it.each(cases)('labels "%s"', (title, body, kind) => {
    expect(classifyKind(title, body).kind).toBe(kind);
  });

  it('a help request with a question mark is help, not a doubt', () => {
    expect(classifyKind('Why is my build failing with this error?', 'please help').kind).toBe('help');
  });

  it('suggests a topic', () => {
    expect(guessTopic('Best course for deep learning?', 'I know some PyTorch')).toBe('ai_ml');
    expect(guessTopic('Placement prep', 'How to prepare my resume for interviews')).toBe('career');
    expect(guessTopic('Hello', 'nice day')).toBeNull();
  });
});
