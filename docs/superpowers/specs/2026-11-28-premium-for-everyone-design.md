# Premium for every member: design

**Date:** 2026-11-28 · **Run:** 133 · **Asked by:** the user ("Every member", then "make it damn good, add everything")

## Why
Premium has 5 small perks (Insights, templates, themes, starred, badge), and the free app looks thin. The user wants Premium to be worth ₹99/month to *every* member, not only group leaders. The free app should also feel complete.

## Ground rules (from AGENTS.md and the Premium page's promises)
- Nothing free is taken away ("No limits added").
- Anonymity, AI rewrites and moderation stay free.
- Premium works on the member's own data only.
- Out of scope, never built:
  - auto-approve, bulk approve or deputies;
  - editing the rewrite;
  - rejection reasons;
  - an audit log;
  - feed anonymity;
  - relevance-based hiding.
- Anonymous messages always use the default tone, so a chosen tone can never hint at who wrote them. This applies to the writing coach too.
- A scheduled message is a normal message when it sends: it is rewritten, then waits for the controller. It is never published directly.

## Approaches considered
1. **Phased, each phase shippable (picked).** Ship each phase with tests and the gates green. This keeps the local machine stable (the Ollama model and web builds already compete for memory).
2. Everything in one pass. Rejected: nothing is visible for a long time, and one failure blocks the lot.
3. Leader-focused Premium. Rejected by the user, who chose every member.

## Phase 1 (this run)
| Feature | Tier | Backend | App |
|---|---|---|---|
| **Writing coach**: preview your draft in up to 4 tones (Professional, Direct, Socratic, Empathetic), pick one, send it | Premium (free keeps one preview in their saved tone) | `POST /groups/:id/messages/preview` takes an optional `tone`; Premium only, refused (`422 tone_anonymous`) on anonymous drafts; stored on `raw_messages.preview_tone`; the worker claim uses it | A "Writing coach" sheet from the composer: tone chips, each with its preview, and "Send this one" |
| **Daily digest**: one summary of everything new across all your groups since you last looked (decisions, questions, busiest groups, what waits for you) | Premium | `GET /me/digest?hours=24`: the existing `summarize()` per group, plus your pending and review counts | A Digest screen, opened from Groups and Profile |
| **Your voice**: private stats on your own messages: sent, accepted rate, median wait for review, anonymous share, per-group counts, last 8 weeks | Premium | `GET /me/stats` (author's own raw messages only) | A "Your voice" screen from Profile |
| **Drafts that survive** closing the app | Free | none (kept on the device) | The composer saves the draft per group |

## Phase 2 (this run, if time allows)
| Feature | Tier | Backend | App |
|---|---|---|---|
| **Schedule send**: "Send tomorrow 9 AM" | Premium | `scheduled_messages` table; `POST /groups/:id/messages/scheduled`, `GET /me/scheduled`, `DELETE /me/scheduled/:id`; a sweep every 30 s turns due rows into normal pending messages plus a rewrite job | A clock button in the composer; a Scheduled list |
| **Remind me** about a published message | Premium | `reminders` table; `POST /messages/published/:id/remind`; the sweep creates a `reminder` notification (no message text in the notification) | "Remind me" in the message menu: in 1 h, tonight, tomorrow |

## Phase 3 (later, a separate run)
- **Translate.** Needs a new worker job kind in the pipeline contract.
- **Files** (PDF/docs). Needs safe file handling.
- **Dark mode.** Many screens use hard-coded light colours; needs a full pass.

## Left to the builder
Copy follows the existing tone of `app_strings.dart`. Mocks mirror every endpoint. Each new screen handles loading, empty, error and success.
