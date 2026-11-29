# Talk It Out: top-tier roadmap (from Run 156)

*Started 2026-11-29. The improvement loop works through this list in order. Tick an item when it ships, and log every run in `LOGS.md`.*

## Goal

Make Talk It Out feel as polished as WhatsApp, Instagram and Threads, and make it smarter than them where it matters for this product: safe, candid conversation. The product rules in `AGENTS.md` still apply. Anonymity stays strict, every group message goes through the controller, and the out-of-scope list stays out.

## What the research says

| Finding | What it means here |
|---|---|
| Motion helps when it is purposeful: it should show that a state changed, not decorate. Pair key taps with a light haptic. ([Tubik](https://blog.tubikstudio.com/ui-design-trends-2026), [Acodez](https://acodez.in/micro-interactions-motion-design/), [Lyssna survey](https://www.lyssna.com/blog/app-design-trends)) | Add haptics and a clear visual answer to like, send, save, follow and accept. Keep endless motion behind `Motion.ambientAllowed`. |
| People on anonymous work apps want real anonymity without verification friction, and strong moderation. Blind is criticised for having no enforced rules. ([TechCrunch](https://techcrunch.com/2018/02/10/hr-has-lost-the-trust-of-employees-here-is-who-has-it-now/), [App Store reviews](https://apps.apple.com/us/app/blind-professional-community/id737534965)) | Keep the controller model. Make the safety pipeline smarter, and keep its messages calm and specific. |
| Yik Yak's word filters were beaten with typos. Moderation that relies on people alone does not scale. ([EdSurge](https://edsurge.com/news/2021-02-05-first-came-juicycampus-then-yik-yak-now-new-anonymous-websites-are-growing-on-campuses), [InsideHook](https://www.insidehook.com/internet/yikyak-returns-plan-moderate-cyberbullying/amp)) | Put a learned toxicity model next to the rules: a neural model judges meaning, not spelling. |
| Retention comes from early value, social loops (replies, follows, direct threads) and rituals. Rewards work when they pay for helpfulness, not volume. ([Higher Logic](https://www.higherlogic.com/?p=18897), [BuddyBoss](https://buddyboss.com/blog/app-engagement-strategies/), [UXCam](https://uxcam.com/blog/how-to-increase-mobile-app-engagement.md)) | Give points for helpful answers (likes received, best answer), show a "Top helpers" strip, and add a weekly prompt. |
| Threads and X added AI summaries of trending topics. X tests AI-drafted Community Notes. Users like built-in translation. ([TechCrunch](https://techcrunch.com/2024/11/22/taking-a-cue-from-x-threads-tests-ai-powered-summaries-of-trending-topics), [PCWorld](https://www.pcworld.com/article/2683029/i-switched-to-instagrams-x-rival-threads-for-a-month-and-i-kind-of-like-it.html)) | Add "Summarise the answers" on busy questions and "See translation" on posts and answers, both from the local model. |
| Flutter teams use flutter_animate for micro-interactions, Lottie for key moments and Rive for interactive animation. ([DEV](https://dev.to/mascotengine/rive-vs-lottie-which-animation-tool-should-flutter-developers-choose-in-2026-lp5)) | The app already has its own motion kit (`motion.dart`, `depth.dart`). Extend it instead of adding a second system. Add a small celebration effect for big moments. |
| Small open models now come close to large ones: MiniLMv2-toxic-jigsaw (23M parameters) scores ROC-AUC 0.986, against 0.986 for its 110M teacher. ([model card](https://huggingface.co/minuva/MiniLMv2-toxic-jigsaw)) | Run neural models on the CPU inside the existing local service. No GPU and no cloud needed. |

## Never build (product rules)

- No typing indicators, "online" dots, or read receipts in groups. They would expose who is writing an anonymous message.
- No "show original", no rejection reasons, no editing of the rewrite, no auto-approve.
- No anonymity in the public feed.
- Relevance stays advisory. It never hides or rejects anything.
- Neural safety scores warn the author and suggest a rewrite. On their own, they never strike or ban anyone. Strikes still come only from the precise rules and from upheld reports.

## Roadmap

### A. Neural NLP engine (pipeline + backend)
- [x] A1. Sentence encoder: a from-scratch NumPy forward pass of the cached multilingual MiniLM, with no PyTorch, checked against sentence-transformers.
- [x] A2. Few-shot classifiers: a softmax head trained on labelled examples for post kind, topic and tone. Leave-one-out accuracy is reported at start-up.
- [x] A3. Neural toxicity: MiniLMv2-toxic-jigsaw (six labels, including hate and threat), run in NumPy, plus multilingual semantic matching against abuse examples. Warn and suggest a rewrite; rules still block.
- [x] A4. `POST /analyze` on the assist service. `/posts/assist` combines rules and the neural result and reports which engine answered. It falls back to rules when the service is down.
- [x] A5. Semantic "Already asked?" search: embeddings, with the lexical score as a fallback.
- [x] A6. Group rewrite worker: neural relevance (agenda against message) and a neural meaning check in the intent-preservation score. Bump `pipeline_version` and document the method in `pipeline/README.md`.

### B. Writing help
- [x] B1. Rephrase on new questions (the user asked for this). Styles: clearer, friendlier, shorter, more professional. Uses the local model. A suggestion is kept only if its meaning matches (embedding similarity), the numbers survive, and it is safe.
- [x] B2. See translation on posts and answers, from the local model, cached per post.
- [x] B3. Summarise the answers on questions with 3 or more answers: key points, and agreements and disagreements.

### C. UI/UX polish
- [x] C1. Header actions: one row of equal round buttons; the stray shield removed.
- [x] C2. Haptics on key actions (like, send, save, follow, accept, toggle), through one helper.
- [x] C3. Celebration effect for first post, best answer and the first accepted message.
- [ ] C4. Screen-by-screen audit against WhatsApp, Instagram and Threads: spacing, alignment, crowding and hierarchy, in light and dark, on phone and laptop. Fix what looks crowded or out of line.
- [ ] C5. Empty states and loading: skeletons everywhere, and friendly copy with a clear next step.

### D. Engagement
- [x] D1. Helpful points: likes on your answers, plus a bonus for best answer, shown on the profile. A "Top helpers this week" strip in the feed.
- [x] D2. Trending in the feed: topics and key phrases rising this week, from the NLP engine.
- [x] D3. A weekly prompt card in the feed.
- [x] D4. Grouped notifications ("Asha and 3 others liked your answer").

### E. Later (needs a decision or more care)
- Link previews: the server must fetch URLs safely, protected against SSRF.
- Smart replies in Q&A.
- A multilingual toxicity model (the XLM-R base model is 1.1 GB).
