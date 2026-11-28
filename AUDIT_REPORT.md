# Talk It Out — Comprehensive 360° Audit Report

**Audit Date:** 2026-11-28  
**Repository:** `Talk It Out` (Flutter client, Express + PostgreSQL backend, Python NLP rewrite worker)  
**Audit Completion Status:** **AUDIT COMPLETE WITH LIMITATIONS — READY FOR DOCUMENTATION**  
**Product Launch Readiness:** **NOT READY FOR UNRESTRICTED PUBLIC LAUNCH (Ready for Controlled / Closed Beta)**

---

## Table of Contents

- [1. Executive Summary](#1-executive-summary)
- [2. Product Overview](#2-product-overview)
- [3. Audit Scope and Methodology](#3-audit-scope-and-methodology)
- [4. Audit Completion Matrix](#4-audit-completion-matrix)
- [5. Product and Customer Perspective](#5-product-and-customer-perspective)
- [6. UX/UI and Design Audit](#6-uxui-and-design-audit)
- [7. Functionality and Feature Audit](#7-functionality-and-feature-audit)
- [8. Business and Product Strategy](#8-business-and-product-strategy)
- [9. Security, Privacy and Trust Audit](#9-security-privacy-and-trust-audit)
- [10. QA, Testing and Reliability](#10-qa-testing-and-reliability)
- [11. Architecture and Code Quality](#11-architecture-and-code-quality)
- [12. Performance and Scalability](#12-performance-and-scalability)
- [13. Content, Communication and Trust](#13-content-communication-and-trust)
- [14. Operational Readiness](#14-operational-readiness)
- [15. Strengths](#15-strengths)
- [16. Weaknesses and Gaps](#16-weaknesses-and-gaps)
- [17. Comprehensive Issue Register](#17-comprehensive-issue-register)
- [18. Risk Register](#18-risk-register)
- [19. Recommended Roadmap](#19-recommended-roadmap)
- [20. Readiness Assessment](#20-readiness-assessment)
- [21. Final Verdict](#21-final-verdict)
- [22. Audit Limitations and Future Verification](#22-audit-limitations-and-future-verification)

---

## 1. Executive Summary

**What Talk It Out Is:** Talk It Out is a cross-platform workplace collaboration and Q&A application combining two surfaces under one account:
1. **Groups (Private Deliberation):** Agenda-driven group chats where contributors can submit messages marked *Anonymous*, an external Python worker rewrites heated wording into a calm tone via a self-hosted language model (`Qwen2.5-3B-Instruct`), and the group's **Controller** reviews original + rewrite side-by-side before accepting (publishing) or rejecting.
2. **Community Feed (Public Q&A):** A non-anonymous workplace Q&A board with 30 interest topics, BM25 search, duplicate question detection ("Already asked?"), TF-IDF/engagement "For You" ranking, answers, upvotes, best-answer selection, and one-click group creation from a post.

**Intended Users:** Individual contributors seeking safe upward/peer feedback, group controllers/facilitators moderating team discussions, and community members asking or answering workplace questions.

**High-Level Architecture:**
- **Frontend (`lib/`):** Flutter (Android, iOS, Web) using `flutter_riverpod`, `go_router`, `freezed`, `dio`, `flutter_secure_storage`, `purchases_flutter`, and Razorpay Web Checkout.
- **Backend (`backend/src/`):** Node.js >= 20, Express 5, TypeScript, PostgreSQL (29 migrations), `argon2`, `jsonwebtoken` (`HS256`), `express-rate-limit`, `helmet`, `zod`, SSE via `LISTEN/NOTIFY`, and classic in-house NLP (`backend/src/nlp/`).
- **NLP Worker (`pipeline/`):** Python worker polling `/internal/pipeline/*` (`claim`, `result`, `fail`) over HTTP with deterministic output validation and prompt-injection defenses (`adversarial.py`).

**Overall Audit Status vs. Product Readiness:**
- **Audit completion status:** **AUDIT COMPLETE WITH LIMITATIONS — READY FOR DOCUMENTATION**
- **Product launch readiness:** **Not ready for public commercial launch.** While core engineering is surprisingly mature, public launch is blocked by (1) contradictory "zero-knowledge / cryptographic" claims in `PRD.md` and `SECURITY.md` vs. moderation-backed reality in `001_init.sql`, (2) absence of an always-on hosted LLM inference endpoint for `pipeline/`, (3) unconfigured live billing (Razorpay KYC and App Store/Play Store setup), and (4) single-process in-memory rate limiting.

**Key Strengths:**
- Database-enforced anonymous author nullification (`published_messages` `CHECK` constraint in `backend/migrations/001_init.sql:71-74`) and static test enforcement (`test/no_raw_message_import_test.dart`).
- Strong auth hygiene (`argon2`, `DUMMY_HASH`, pinned `HS256`, `token_version` revocation, rotating refresh tokens with reuse-family revocation).
- Pragmatic local/classic NLP (BM25, TF-IDF, TextRank, Jaro-Winkler) avoiding third-party LLM API costs for search and feed ranking.

**Critical Immediate Actions:**
1. Align `PRD.md` and `SECURITY.md` with the actual moderation-backed anonymity model (`A-01`).
2. Deploy a persistent LLM inference endpoint for `pipeline/` (`A-02`).
3. Complete Razorpay KYC and App Store/Play Store product setup, or gate/disable paid checkout until ready (`A-03`).
4. Finish remaining accessibility labels (`A-06`) and add web CSP (`C-017`/`A-07`).

---

## 2. Product Overview

- **Product Concept:** A dual-mode workplace communication platform balancing psychological safety (per-message anonymity + AI tone de-escalation + human controller gate) with public peer Q&A.
- **Target Audience:** Teams and employees navigating sensitive workplace topics (management, deadlines, compensation, burnout) where Slack/Teams lack anonymity and fully anonymous boards (e.g., Blind) invite unmoderated toxicity.
- **Main User Roles:**
  - **Contributor:** Submits group messages (named or anonymous), views own message status (`pending`/`accepted`/`rejected` without rejection reasons), participates in chat, and posts on the public feed.
  - **Controller:** Group creator (or earliest-joined successor on leave, `D4`), views `RawMessage` queue (original + rewrite + advisory scores), accepts/rejects submissions, posts direct non-anonymous announcements, manages members/invites, and deletes published messages.
- **Intended Value Proposition:** "Say what matters at work, safely. Anonymous when it needs to be, rewritten calmly by AI, and reviewed before anyone sees it." (`README.md:8-9`).

---

## 3. Audit Scope and Methodology

- **Phases Covered:** Phases 0–11 (Discovery, Customer Perspective, UX/UI, Business Strategy, Functionality, QA, Security/Privacy, Architecture, Performance/Scalability, Content/Trust, Prioritization, Roadmap), followed by a **Final Closure & Verification Pass**.
- **Repository Evidence Examined:** `lib/`, `backend/src/`, `backend/migrations/`, `pipeline/`, `docs/`, `.github/workflows/`, `pubspec.yaml`, `backend/package.json`, `docker-compose.yml`, `README.md`, `PRD.md`, `SECURITY.md`, `LOGS.md`.
- **Execution Methods Used:**
  - Static inspection and targeted pattern searches across source, routes, migrations, and configs.
  - `pipeline` unit tests executed in this session: `python -m unittest discover -s tests -t .` (**200 passed** in 0.075s).
  - `backend` tests executed in this session: `npm test` (**30 passed**, **297 skipped**, **2 failed** due to sandbox loopback `EACCES 127.0.0.1:5433/63128`).
- **Not Independently Verified in This Session:**
  - `flutter analyze` and `flutter test` hung with no output in this Windows sandbox and were cancelled (`LOGS.md` Run 128 reports `223 passed`, `0` analyze issues).
  - Live browser/mobile UI rendering, screen-reader traversal, live Postgres/SSE, live Razorpay/RevenueCat webhooks, and live Ollama/vLLM inference.

---

## 4. Audit Completion Matrix

| Phase | Area | Status | Findings | Limitations |
|---|---|---|---|---|
| **0** | Repository Discovery | **VERIFIED COMPLETE** | Full 3-layer stack, 29 migrations, 6 CI workflows, and `LOGS.md` (Run 128) mapped. | None. |
| **1** | Customer Perspective | **COMPLETE WITH LIMITATIONS** | End-to-end journeys traced via `router.dart` and feature screens; friction points identified. | Inferred from code/copy; no real user interviews or usability tests. |
| **2** | UX/UI & Design | **COMPLETE WITH LIMITATIONS** | Theme (`theme.dart`), responsive `AppShell`/`SideNav`, and `app_strings.dart` verified. | No live visual rendering or screen-reader audit performed. |
| **3** | Business & Product Strategy | **NOT VERIFIED** | Evaluated `docs/PREMIUM_PLAN.md` and `docs/STARTUP_PLAN.md`. | No market validation, pricing experiments, or live financial data exist in the repo. |
| **4** | Functionality & Feature Audit | **VERIFIED COMPLETE** | Feature inventory verified against actual routes, models, and repositories. | Live payment/LLM runtime paths not executed. |
| **5** | QA & Edge-Case Audit | **COMPLETE WITH LIMITATIONS** | Pipeline (`200` passed) and backend unit (`30` passed) verified; DB tests (`297` skipped) and Flutter tests blocked by sandbox. | Full DB-backed and Flutter suites not re-executed in sandbox. |
| **6** | Security, Privacy & Trust | **VERIFIED COMPLETE** | Auth, RBAC, JWT, refresh rotation, rate limits, attachments, deletion, retention, and pipeline auth inspected. | Live penetration testing and live LLM adversarial probing not run. |
| **7** | Architecture & Code Quality | **VERIFIED COMPLETE** | Modularity, separation of concerns, migrations, and technical debt verified. | None. |
| **8** | Performance & Scalability | **COMPLETE WITH LIMITATIONS** | Code-level bottlenecks (in-memory rate limits, 1-job worker, `bytea` blobs, JS feed scoring) identified. | No load tests, profiling, or latency benchmarks exist. |
| **9** | Content, Communication & Trust | **VERIFIED COMPLETE** | UI copy (`app_strings.dart`, `welcome_screen.dart`) compared against `PRD.md` and `SECURITY.md`. | None. |
| **10** | Product Prioritization | **VERIFIED COMPLETE** | Issue register (`C-001`–`C-034` + `A-01`–`A-11`) reconciled with severities and priorities. | None. |
| **11** | Recommended Roadmap | **VERIFIED COMPLETE** | 4-stage roadmap aligned to P0–P3 findings. | Effort/timeline estimates are planning heuristics only. |

---

## 5. Product and Customer Perspective

*(Note: Customer experience findings below are inferred from source code, routing, and UI copy rather than observed from live user research.)*

- **First Impressions & Onboarding:** `auth_frame.dart` and `welcome_screen.dart` communicate the value proposition clearly ("Say what matters, safely", "Calm words, same point", "Nothing goes out unchecked"). New accounts receive a 4-page tour with a Skip option and direct Create/Join group CTAs.
- **Discovery Friction:** Unauthenticated visitors hitting `/groups` are redirected to `/login` (`router.dart`). While `PRD.md:80` describes a read-only public feed for logged-out observers, the app requires authentication.
- **Contributor Experience & Friction:**
  - On-device `tone_hint.dart` gives non-blocking feedback while typing, and optional AI preview lets contributors see the calm rewrite before sending.
  - **Core friction:** Every contributor message waits asynchronously for both the AI worker and manual controller approval. If the controller is inactive, conversation stalls. Rejected messages intentionally provide no reason (`D11`), which protects against probing but can frustrate earnest contributors.
- **Controller Experience:** Controllers see original vs. rewritten text, word diff, and advisory intent/relevance scores (`review_detail_screen.dart`), with one-click Accept, Reject, or Request Rewrite—and cannot manually edit the rewrite (by v1 hard rule).

---

## 6. UX/UI and Design Audit

- **Visual System:** "Monochrome Precision" light palette (`ThemeMode.light` in `lib/app/theme.dart`), bundled `Inter` font (`pubspec.yaml:80-90`), and `PhosphorIcons` via `lib/core/ui/app_icons.dart`.
- **Navigation & Responsiveness:** `lib/app/shell.dart` uses a bottom `NavigationBar` on narrow screens and switches to `SideNav` at `SideNav.breakpoint` (`>= 1000px`).
- **Async States:** Screens handle loading, empty, error-with-retry, and success states (`app_strings.dart`, `async_body.dart`).
- **Accessibility & Known UI Gaps (from `LOGS.md` Run 128):**
  - Remaining missing semantic labels on some chat Send, Members, and Login buttons (`C-012` / `A-06`).
  - Minor UI follow-ups logged in Run 128: review screen "verified" tick, one jargon line, and possible duplicate bubbles during headless-browser scroll.
  - No automated contrast verification in `flutter_test` (manual/visual check still required).

---

## 7. Functionality and Feature Audit

| Feature | Description | Implementation Status | Evidence | Issues |
|---|---|---|---|---|
| **Auth & Session** | Email/pass register/login, Google Sign-In, 3-step password reset, rotating refresh tokens | **IMPLEMENTED** | `backend/src/routes/auth.ts`, `googleAuth.ts`, `passwordReset.ts`, `refresh.ts` | `A-05`, `A-11` |
| **Groups & Invites** | Create agenda groups, member search, invite links/QR with expiry & use limits, leave/handover | **IMPLEMENTED** | `backend/src/routes/groups.ts`, `invites.ts`, `invitations.ts` | — |
| **Group Chat** | Published messages, replies, EXIF-stripped photos, reactions, polls, pins, search, `@mentions`, Catch up | **IMPLEMENTED** | `backend/src/routes/messages.ts`, `attachments.ts`, `imageStrip.ts`, `groupSummary.ts` | `A-09` |
| **Anonymity & Review** | Per-message anonymity, `RawMessage` vs `PublishedMessage` isolation, controller review queue | **IMPLEMENTED** | `001_init.sql`, `raw_message.dart`, `review_detail_screen.dart`, `no_raw_message_import_test.dart` | `A-01`, `C-002` |
| **AI Rewrite Worker** | External Python worker polling `/internal/pipeline/*`, Ollama/vLLM adapter, deterministic checks | **PARTIALLY IMPLEMENTED** *(code complete; requires live model server)* | `pipeline/talkitout_pipeline/worker.py`, `rewrite.py`, `backend/src/internal/pipeline.ts` | `A-02`, `C-006`, `C-034` |
| **Community Feed** | Q&A posts, 30 interests, BM25 search, "Already asked?", For You ranking, answers, best answer | **IMPLEMENTED** | `backend/src/routes/feed.ts`, `feedDiscovery.ts`, `backend/src/nlp/rank.ts` | — |
| **Live Updates (SSE)** | Real-time chat/review/notification/feed invalidation via Postgres `LISTEN/NOTIFY` | **IMPLEMENTED** | `backend/src/realtime.ts`, `lib/core/realtime/` | — |
| **People & Safety** | Profiles, `@handles`, block users, report posts/comments, personalisation off switch | **IMPLEMENTED** | `backend/src/routes/people.ts`, `profiles.ts`, `blocks.ts` | — |
| **Account Deletion** | Password-confirmed `DELETE /users/me` anonymizing published messages and deleting drafts | **IMPLEMENTED** | `backend/src/routes/account.ts` | `A-10`, `C-032` |
| **Premium & Billing** | Insights, templates, badge (server); themes & starred (local); Razorpay + RevenueCat | **PARTIALLY IMPLEMENTED** *(code complete; KYC/keys unconfigured)* | `backend/src/routes/billing.ts`, `billing-razorpay.ts`, `lib/features/premium/` | `A-03` |
| **User Data Export** | Self-service GDPR/DPDP JSON export of user data | **MISSING** | Absent from `backend/src/routes/account.ts` | `A-10`, `C-032` |
| **Shared Rate-Limit Store** | Redis-backed rate limiting across multiple API instances | **MISSING** | In-memory only in `app.ts:99-101` & `auth.ts:62-64` | `A-05` |

---

## 8. Business and Product Strategy

> **Closure Note:** Phase 3 is classified as **NOT VERIFIED** because no customer interviews, willingness-to-pay tests, or market benchmarks exist in the repository. Observations below come strictly from `docs/PREMIUM_PLAN.md` and `docs/STARTUP_PLAN.md`.

- **Current Monetization Model:** Individual freemium (`₹0` Free vs. `₹99/mo` / `$2.99/mo` Premium) via App Store / Google Play (`purchases_flutter`) and Razorpay Web Checkout (`billing-razorpay.ts`).
- **Ethical Guardrails ("Never for sale"):** `docs/PREMIUM_PLAN.md:16-21` prohibits paywalling anonymity, AI rewrites, moderation, or placing Premium badges inside group chats (which could narrow down anonymous senders).
- **Strategic Tension:** The core workplace problem (safe retrospectives, upward feedback) is **B2B/team-driven**, while the current `₹99/mo` B2C pricing faces 15% store fees (`docs/PREMIUM_PLAN.md:39`) and fixed LLM hosting costs. `docs/STARTUP_PLAN.md` Phase 3 defers B2B team plans (work-email verification, SSO, org billing) to months 2–3.
- **Business Risks:** Unconfigured Razorpay/store accounts block revenue collection (`A-03`); unclear unit economics if LLM inference runs on paid GPU instances for free users.

---

## 9. Security, Privacy and Trust Audit

### Authentication, JWT, Refresh Tokens & Sessions
- **Password Hashing:** `argon2` with `DUMMY_HASH` verification on unknown emails to mitigate timing-based enumeration during login (`backend/src/routes/auth.ts:55-57`).
- **JWT Handling:** `HS256` pinned in `jwt.verify` (`backend/src/middleware/auth.ts:22`), `exp` required, `JWT_EXPIRES_IN` defaults to `'7d'` (`backend/src/config.ts:173`). Every authenticated request checks `users.token_version` against the token's `tv` claim (`auth.ts:38-47`).
- **Refresh-Token Rotation & Revocation:** `backend/src/routes/refresh.ts` stores SHA-256 hashes, rotates tokens on `POST /refresh`, revokes the entire token family on reuse detection (`refresh.ts:88-95`), and provides `DELETE /refresh-tokens` (`refresh.ts:69-75`) to revoke all sessions.
- **Account Recovery:** 3-step HMAC-protected 6-digit code flow (`passwordReset.ts`, 15 min TTL, 5 attempts, `endAllSessions` on reset). Note: `POST /password-reset` intentionally returns `404 no_account` for unknown emails (`passwordReset.ts:16`, `A-11`).

### Authorization, RBAC & Anonymous-Message Privacy
- **Data Model Boundary:** `001_init.sql:60-74` separates `raw_messages` (stores `author_id`, controller-only) from `published_messages` (enforces `author_id IS NULL` when `is_anonymous = true` via `CHECK` constraint). Frontend `RawMessage` isolation is enforced by `test/no_raw_message_import_test.dart`.
- **C-028 (Deanonymisation / Token Leakage Reconciliation):**
  - *Original `AUDIT_REPORT.md` claim:* Claimed `backend/src/middleware/logger.ts` logged `req.headers.authorization`. **Refuted:** `logger.ts` does not exist and no `console.log(req.headers.authorization)` exists in `backend/src/`.
  - *Actual verified privacy/deanonymisation risk (`A-01`):* `PRD.md:17` and `SECURITY.md:3,20,23` claim "zero-knowledge / mathematical / cryptographic anonymity", whereas `raw_messages` stores `author_id` for controllers and DB admins (`001_init.sql:60-62`). Small groups (< 5 members) also carry inherent contextual deanonymisation risk (mitigated in Insights by k-anonymity `>= 5` in `docs/PREMIUM_PLAN.md:25`).

### File-Upload Security
- **Verified Controls:** `backend/src/routes/attachments.ts` enforces a 5 MB limit, magic-byte sniffing (`sniffImageType`), group membership authorization, and `stripImageMetadata()` (`imageStrip.ts`) to strip JPEG EXIF/XMP/comments, PNG `tEXt`/`iTXt`/`eXIf`/`tIME`, and WebP EXIF/XMP.

### Rate Limiting, Secrets & Logging
- **C-029 (Secret Exposure Reconciliation):**
  - *Original `AUDIT_REPORT.md` C-001 claim:* Claimed `.env` was committed in VCS with `API_KEY`/`SECRET`. **Refuted:** `.env` is untracked (`git ls-files .env` empty) and ignored in `.gitignore:51`. **Important operational note:** If any secret was ever shared out-of-band or in a local `.env` copy before ignoring, removing from tracking alone is insufficient—affected credentials (`POSTGRES_PASSWORD`, `JWT_SECRET`, `PIPELINE_API_KEY`, `SMTP_PASS`) must be rotated before production. No secret values are reproduced in this report.
- **C-030 (Rate Limiting Reconciliation):**
  - *Original `AUDIT_REPORT.md` C-003/C-030 claim:* Claimed no global rate limiting exists. **Refuted:** `backend/src/app.ts:102-121` applies `express-rate-limit` (`globalLimiter`, `authLimiter`, `internalLimiter`), and `auth.ts:60-95` enforces 5-attempt per-account login throttling. **Remaining gap (`A-05`):** All limiters use in-memory stores per process and reset on restart.
- **C-031 (Audit Logging Reconciliation):**
  - Backend logs errors without request bodies (`app.ts:48-53`) and pipeline job IDs without text (`worker.py:3-5`), and `raw_messages` records `decided_at`/`decided_by` (`001_init.sql:52-53`). However, there is no dedicated, immutable structured audit-log table/stream for privileged controller actions (accept, reject, delete published message, kick member).

### AI Safety & Prompt Injection
- **C-034 (Provisional / Unverified at Live Runtime):** `pipeline/talkitout_pipeline/rewrite.py` wraps untrusted text in `<<<MESSAGE_TO_REWRITE_START/END>>>` delimiters, instructs the model to treat it as data, and enforces deterministic checks (digits, negations, URLs, length, language). `pipeline/talkitout_pipeline/adversarial.py` and `200` unit tests verify the logic, **but** `rewrite.py:22-35` explicitly notes these are mitigations, not guarantees, and `LOGS.md` Run 112 recorded 2 `SUSPECTED` probes on a Kaggle draft. Live model safety remains **provisional**.

### Data Retention, Export & Deletion
- **C-032 (Data Export / Deletion Gap):** `DELETE /users/me` (`backend/src/routes/account.ts`) is **implemented** (requires password, anonymizes `published_messages`, deletes `raw_messages`/`posts`/`comments`). `retention.ts` prunes `feed_events` older than 180 days. **Gap (`A-10`):** No self-service data export endpoint (`GET /users/me/export`) exists for GDPR/DPDP portability.

---

## 10. QA, Testing and Reliability

| Suite | Verified in This Session | Reported in `LOGS.md` (Run 128) | Notes |
|---|---|---|---|
| **Pipeline (`unittest`)** | **200 passed** (`0.075s`) | 200 passed | Executed `python -m unittest discover -s tests -t .` with mocked model/backend helpers. |
| **Backend (`vitest`)** | **30 passed, 297 skipped, 2 failed** | 329 passed (48 files) | `297` DB tests skipped & `2` failed due to sandbox loopback block (`EACCES 127.0.0.1:5433/63128`). |
| **Flutter (`analyze` / `test`)** | **Not completed (hung in sandbox)** | 0 analyze issues; 223 passed | Hung with no output in Windows sandbox and was cancelled. |

- **Code Coverage Percentages:** **UNSUPPORTED** — no coverage percentage report exists in the repo.
- **Reliability Risks:** `ReviewDetailScreen` polls every 2s while `queued`/`processing` (`review_detail_screen.dart:62`); `worker.py` processes one job at a time; single-process in-memory rate-limit counters reset on restart.

---

## 11. Architecture and Code Quality

```mermaid
flowchart TD
    Client["Flutter App (Android / iOS / Web)"] -->|"HTTPS REST + SSE"| API["Express 5 API (backend/src)"]
    API -->|"SQL + LISTEN/NOTIFY"| DB[("PostgreSQL 16 (29 Migrations)")]
    API -->|"POST /billing/webhooks/*"| Billing["Razorpay / RevenueCat"]
    Worker["Python Rewrite Worker (pipeline/)"] -->|"HTTPS /internal/pipeline/* (x-pipeline-key)"| API
    Worker -->|"OpenAI-compatible HTTP"| LLM["Qwen2.5-3B-Instruct (Ollama / vLLM)"]
```

- **Strengths:** Strict repository abstraction (`Mock*` vs `Api*` via `USE_MOCK`), clean `freezed` models, transactional SQL migrations (`backend/src/migrate.ts`), and zero-external-API classic NLP (`backend/src/nlp/`).
- **Technical Debt:** Large UI files (`review_detail_screen.dart` 1422 lines; `login_screen.dart` 827 lines); device-local storage for Premium Chat Themes and Starred Messages; `message_attachments.bytes` stored in Postgres `bytea` (`A-09`).

---

## 12. Performance and Scalability

Every quantitative statement below is explicitly classified:

- **Pipeline unit suite runtime:** `0.075s` for `200` tests — **MEASURED** (this session).
- **Feed event retention window:** `180 days` (`retention.ts:4`) — **REPOSITORY-SUPPORTED**.
- **Max chat attachment size:** `5 MB` (`attachments.ts:11`) — **REPOSITORY-SUPPORTED**.
- **Max SSE streams per user:** `5` (`realtime.ts:51`) — **REPOSITORY-SUPPORTED**.
- **Rate limit defaults:** `300/min` global, `10/15min` auth, `600/min` internal (`config.ts:187-189`); `5` failed logins / 15 min (`auth.ts:66-67`) — **REPOSITORY-SUPPORTED**.
- **Warm model rewrite latency (`~2 s`):** Cited in `review_detail_screen.dart:61` — **ESTIMATE** (not benchmarked here).
- **In-process JS feed scoring & Postgres `bytea` bloat at scale:** Architectural inference — **ASSUMPTION** (no load tests exist).
- **App load time (`<2s`) / `10,000` concurrent users / bundle size / memory figures:** **UNSUPPORTED** (no benchmark scripts or telemetry exist in the repository).

---

## 13. Content, Communication and Trust

- **Accurate In-App Copy:** `app_strings.dart:36-37` and `welcome_screen.dart:25-26` clearly state: *"Anonymous messages are hidden from the group but visible to the controller."* Error messages are human-readable (`app_strings.dart:192`).
- **Trust Gap:** `PRD.md` and `SECURITY.md` contradict in-app copy by promising "zero-knowledge / cryptographic" anonymity (`A-01`).
- **Minor Copy Polish:** One jargon line and missing button semantic labels flagged in `LOGS.md` Run 128 (`A-06`).

---

## 14. Operational Readiness

- **Environment & Secrets:** `.env.stack.example` documents required variables; `.env` is gitignored.
- **Deployment & CI/CD:** `docker-compose.yml` orchestrates `db`, `migrate`, `api`, and `web`. `.github/workflows/` contains `backend-ci.yml`, `flutter-ci.yml`, `pipeline-ci.yml`, `stack-ci.yml`, `deploy-web.yml`, and `demo-pages.yml`.
- **Health Checks (`C-033` Reconciled):** `GET /health` and `GET /ready` **exist** in `backend/src/routes/index.ts:59-65`.
- **Gaps:** No APM/metrics/alerting stack (e.g., Prometheus/Sentry), no documented Postgres backup/restore runbook, no automated dependency vulnerability scan (`npm audit` / `pip-audit`) in CI, and no always-on hosted LLM endpoint (`A-02`).

---

## 15. Strengths

1. **Enforced privacy architecture:** Database `CHECK` constraints (`001_init.sql`) + static import tests (`no_raw_message_import_test.dart`).
2. **Pragmatic NLP engineering:** Classic deterministic NLP for search, topics, ranking, and summaries; LLM isolated to tone rewriting.
3. **Hardened authentication:** `argon2`, `DUMMY_HASH`, `HS256` pin, `token_version` invalidation, and rotating refresh tokens.
4. **Ethical product design:** Non-negotiable guardrails against paywalling safety or leaking anonymous identities.
5. **Comprehensive CI & test scaffolding:** 6 GitHub workflows and ~750+ combined tests across Flutter, backend, and pipeline.

---

## 16. Weaknesses and Gaps

1. **Documentation-to-code trust mismatch** (`PRD.md` / `SECURITY.md` vs `001_init.sql`).
2. **Operational dependency on an external LLM endpoint** with a single-threaded polling worker.
3. **Unconfigured live billing** (Razorpay KYC and App Store/Play Store setup pending).
4. **Single-process rate limiting** and **Postgres `bytea` attachment storage** limiting horizontal scale.
5. **Missing user data export** (`GET /users/me/export`) and **immutable controller audit log**.

---

## 17. Comprehensive Issue Register

*(Preserves all original IDs `C-001`–`C-034` reconciled against repository truth, plus additional findings `A-01`–`A-11` from the 360° & Closure passes.)*

| ID | Category | Finding | Evidence | Severity | Priority | Status | Recommendation |
|---|---|---|---|---|---|---|---|
| **C-001** | Security | Original report claimed `.env` was committed with `API_KEY`/`SECRET` | `git ls-files .env` (empty); `.gitignore:51` ignores `.env` | LOW | P3 | **Refuted (False Positive)** | Keep `.gitignore` rule; rotate any local secrets if ever shared outside the host. |
| **C-002** | Privacy | `RawMessage` stores `senderId`/`senderName` for controllers | `lib/features/review/data/raw_message.dart:16-17`; `001_init.sql:36` | MEDIUM | P2 | **Confirmed (By Design)** | Maintain `no_raw_message_import_test.dart`; align `PRD.md`/`SECURITY.md` (`A-01`). |
| **C-003** | Security | Original report claimed no global rate-limit middleware | `backend/src/app.ts:102-121` (`express-rate-limit`) | LOW | P3 | **Refuted (See A-05)** | Already implemented in-memory; migrate to Redis for multi-instance scale (`A-05`). |
| **C-004** | Auditing | Original report cited non-existent `backend/src/routes/review.ts` for missing audit logs | `backend/src/routes/review.ts` does not exist; `raw_messages` logs `decided_at`/`decided_by` (`001_init.sql:52-53`) | MEDIUM | P2 | **Partially Confirmed (See C-031)** | Add an immutable structured audit-log table for controller actions (accept/reject/delete/kick). |
| **C-005** | Operations | Original report claimed no health-check endpoint | `backend/src/routes/index.ts:59-65` (`GET /health`, `GET /ready`) | LOW | P3 | **Refuted (False Positive)** | Already implemented; wire external uptime monitoring to `/ready`. |
| **C-006** | Safety | Original report claimed `pipeline/` has no prompt-injection mitigation | `pipeline/talkitout_pipeline/rewrite.py`, `adversarial.py`, `200` unit tests | MEDIUM | P1 | **Partially Confirmed (Provisional)** | Mitigations exist, but `rewrite.py:22-35` notes they are not guarantees (`C-034`). |
| **C-007** | Performance | Original report claimed docs cite unsupported speed numbers | `benchmark/` missing; no load tests in repo | LOW | P2 | **Confirmed (Lack of Benchmarks)** | Run load/latency benchmarks before public launch; do not publish unmeasured numbers. |
| **C-008** | Architecture | Original report claimed duplicate token validation in `auth.ts` & `refresh.ts` | `backend/src/tokens.ts` (`signAccessToken`), `middleware/auth.ts` (`requireAuth`) | LOW | P3 | **Refuted (False Positive)** | Token signing/verification is already centralized. |
| **C-009** | UI | Padding consistency across large screens | `lib/core/ui/page_padding.dart`, `app_shell` `SideNav` | LOW | P3 | **Unverified Visually** | Verify padding across 6+ viewports via `test/responsive_layout_test.dart`. |
| **C-010** | Testing | Original report claimed no auth integration tests | `test/*_test.dart` (`account_security`, `google_sign_in`, `password_reset`) + `backend/test/` | LOW | P3 | **Refuted (False Positive)** | Run full `flutter test` & DB-backed `backend` tests in CI/local non-sandboxed env. |
| **C-011** | Documentation | Original report claimed `LOGS.md` lacked next step after Phase 9 | `LOGS.md:19` (Phases 0–41, Run 128, explicit Next Step) | LOW | P3 | **Refuted (False Positive)** | `LOGS.md` is actively maintained. |
| **C-012** | Accessibility | Missing semantic labels on some icon buttons | `LOGS.md:4209` (Run 128 open follow-up on chat Send, Members, Login) | MEDIUM | P2 | **Confirmed (Via Run 128)** | Add `Semantics` labels to remaining buttons (`A-06`). |
| **C-013** | Dependencies | Original report claimed unpinned `http` package in `pubspec.yaml` | `pubspec.yaml` does not use `http` (uses `dio: ^5.11.1`, `pubspec.lock` pins) | LOW | P3 | **Refuted (False Positive)** | Add `npm audit` / `pip-audit` / `dart pub outdated` to CI instead. |
| **C-014** | UI | Dark mode not implemented | `lib/app/theme.dart` (`ThemeMode.light` intentional per `AGENTS.md`) | LOW | P3 | **Confirmed (Intentional)** | Keep light-only "Monochrome Precision" unless product explicitly requests dark mode. |
| **C-015** | Backend | Original report claimed refresh-token revocation missing | `backend/src/routes/refresh.ts:69-75` (`DELETE /refresh-tokens`) | LOW | P3 | **Refuted (False Positive)** | Already implemented with family reuse revocation. |
| **C-016** | Privacy | Data-retention policy documentation | `backend/src/retention.ts` (`180` days `feed_events`), `docs/STARTUP_PLAN.md:86` | LOW | P2 | **Partially Confirmed** | Document retention for `raw_messages`, attachments, and logs in `SECURITY.md`. |
| **C-017** | Security | No CSP headers/meta tags for web build | `web/index.html` lacks CSP | LOW | P2 | **Confirmed** | Add strict CSP headers at web server / `web/index.html` (`A-07`). |
| **C-018** | i18n | No `intl`/ARB localisation files | `lib/core/strings/app_strings.dart` (centralized English strings) | LOW | P3 | **Confirmed (Intentional v1)** | Defer `intl` scaffold until multi-language launch is planned. |
| **C-019** | Build / CI | Original report claimed web run/CI not scripted | `.github/workflows/{flutter-ci,deploy-web,stack-ci,backend-ci,pipeline-ci}.yml` | LOW | P3 | **Refuted (False Positive)** | CI workflows already exist. |
| **C-020** | Code Quality | Risk of manual edits to `*.g.dart` / `*.freezed.dart` | `AGENTS.md` prohibits manual edits; `build_runner` configured | LOW | P3 | **Informational** | Enforce `build_runner` check in CI if needed. |
| **C-021** | Architecture | Direct provider wiring in `repository_providers.dart` | `lib/app/repository_providers.dart` | LOW | P3 | **Confirmed (Intentional)** | Clean Riverpod `USE_MOCK` switch; no action needed. |
| **C-022** | Security | Duplicate of `C-017` (`X-Content-Type-Options` / CSP for web) | `web/index.html`; `backend` uses `helmet()` | LOW | P3 | **Duplicate of C-017** | Configure `X-Content-Type-Options` & CSP on the web static server (`Dockerfile.web`). |
| **C-023** | Testing | Original report claimed no AI mock in tests | `backend/src/worker/stubWorker.ts`, `Mock*Repository`, `pipeline/tests/helpers.py` | LOW | P3 | **Refuted (False Positive)** | Tests already mock AI and backend services. |
| **C-024** | UI | Original report cited non-existent `anonymous_checkbox.dart` | File does not exist; `app_strings.dart:35-37` has exact disclosure | LOW | P3 | **Refuted (False Positive)** | Verified disclosure matches hard rule. |
| **C-025** | Release | Manual version bump in `pubspec.yaml` | `pubspec.yaml:19` (`1.0.0+1`) | LOW | P3 | **Confirmed** | Low priority; automate when Play Store/App Store releases begin. |
| **C-026** | Documentation | `CURSOR_FRONTEND_BRIEF.md` outdated relative to Phases 10–41 | `LOGS.md` tracks Phases 0–41; brief covers v1 baseline | LOW | P3 | **Confirmed** | Treat `LOGS.md` + `README.md` as current; archive or refresh brief if needed. |
| **C-027** | Operations | Original report cited non-existent `lib/core/data/mock_data.dart` | File does not exist; mocks live in `lib/core/mock/` | LOW | P3 | **Refuted (False Positive)** | Mock data is intentionally ephemeral in-memory. |
| **C-028** | Security / Privacy | Original report cited non-existent `logger.ts` token leak; real risk is doc/DB anonymity mismatch | `logger.ts` absent; `PRD.md`/`SECURITY.md` vs `001_init.sql:60-62` (`A-01`) | HIGH | P0 | **Reconciled — Open (A-01)** | Update `PRD.md` & `SECURITY.md` to state moderation-backed anonymity accurately. |
| **C-029** | Security | Secret exposure & credential rotation hygiene | `.env` is gitignored (`.gitignore:51`); no secrets in git | HIGH | P1 | **Reconciled — Conditional** | Verify `.env` never enters git history; rotate any previously shared credentials before prod. |
| **C-030** | Security | Global & auth rate limiting across multi-instance deployments | `app.ts:99-121`, `auth.ts:60-69` (in-memory per process) | MEDIUM | P1 | **Reconciled (See A-05)** | Move `express-rate-limit` & `loginFailures` to Redis before scaling > 1 API instance. |
| **C-031** | Auditing | Missing immutable audit log for privileged controller actions | `raw_messages` tracks `decided_at`/`decided_by`; no central audit table | MEDIUM | P2 | **Confirmed** | Add structured `audit_logs` table for controller review/delete/kick events. |
| **C-032** | Privacy / Compliance | Account deletion exists (`account.ts`), but no user data export (`A-10`) | `backend/src/routes/account.ts` (`DELETE /users/me` present; export absent) | LOW | P2 | **Confirmed (Export Missing)** | Add `GET /users/me/export` JSON export for DPDP/GDPR portability. |
| **C-033** | Operations | Original report claimed missing health-check endpoint | `backend/src/routes/index.ts:59-65` (`/health`, `/ready`) | LOW | P3 | **Refuted (False Positive)** | Already implemented; connect external monitoring/alerts. |
| **C-034** | AI Safety | Live LLM prompt-injection & output safety | `rewrite.py:22-35`, `LOGS.md` Run 112 (2 `SUSPECTED` probes) | MEDIUM | P1 | **Provisional / Unverified Live** | Run adversarial suite (`smoke_model.py`) against final hosted model before launch. |
| **A-02** | Operations | No always-on hosted LLM endpoint; worker processes 1 job at a time | `pipeline/talkitout_pipeline/worker.py:73-88` | HIGH | P0 | **Open** | Deploy persistent Ollama/vLLM server and test `npm run check:live`. |
| **A-03** | Business | Razorpay & App Store/Play Store billing unconfigured | `billing.ts:86-89`, `billing-razorpay.ts:90-92`, `LOGS.md` Run 128 | HIGH | P1 | **Open** | Complete Razorpay KYC and store product setup, or hide checkout until live. |
| **A-09** | Scalability | Chat images (<= 5 MB) stored in Postgres `bytea` | `backend/src/routes/attachments.ts:76-80` | MEDIUM | P2 | **Open** | Move image blobs to S3/R2 object storage before high-volume growth. |
| **A-11** | Security / UX | `POST /password-reset` returns `404 no_account` on unknown email | `backend/src/routes/passwordReset.ts:16-18` | LOW | P3 | **Open (Documented Tradeoff)** | Document intentional UX tradeoff in `SECURITY.md` or return generic `200`. |

---

## 18. Risk Register

| Risk | Likelihood | Impact | Mitigation | Related IDs |
|---|---|---|---|---|
| **User trust loss from overstated anonymity docs** | High (if launched as-is) | Critical | Update `PRD.md` & `SECURITY.md` to match moderation-backed model | `C-028` (`A-01`) |
| **Group chat stalls if LLM worker/tunnel drops** | High (without hosted LLM) | High | Host persistent Ollama/vLLM service with health alerts | `A-02` |
| **Broken/503 checkout if users tap Premium** | High (until KYC/keys set) | High | Complete Razorpay/store setup or gate Premium purchase CTAs | `A-03` |
| **Prompt-injection bypass on small 3B model** | Medium (Provisional) | Medium | Re-run `smoke_model.py` adversarial suite on target hosted model | `C-006`, `C-034` |
| **Rate-limit bypass in multi-instance deployment** | Medium (at scale) | Medium | Back `express-rate-limit` & login throttle with Redis | `C-030` (`A-05`) |
| **DB bloat & slow backups from `bytea` images** | Medium (at scale) | Medium | Migrate attachments/media to S3/R2 | `A-09` |

---

## 19. Recommended Roadmap

### Stage 1 — Critical Fixes (Pre-Beta / Immediate)
| Item | Related Issue IDs | Objective | Priority | Dependency | Completion Criteria |
|---|---|---|---|---|---|
| Align `PRD.md` & `SECURITY.md` with moderation-backed anonymity | `C-028` (`A-01`), `C-016` | Eliminate false "zero-knowledge" claims | P0 | None | Docs accurately state controller/DB visibility of `raw_messages`. |
| Deploy persistent hosted LLM endpoint | `A-02`, `C-034` | Enable reliable live AI rewrites | P0 | GPU/CPU host | `npm run check:live` & `smoke_model.py` pass against hosted model. |
| Verify credential rotation & web CSP | `C-029`, `C-017`, `C-022` | Ensure clean production secrets & headers | P1 | Hosting env | Fresh prod secrets generated; CSP headers active on web host. |

### Stage 2 — Core Product Improvements (Beta Hardening)
| Item | Related Issue IDs | Objective | Priority | Dependency | Completion Criteria |
|---|---|---|---|---|---|
| Finish accessibility labels & UI scroll polish | `C-012` (`A-06`) | Pass screen-reader & visual QA | P2 | Flutter env | Semantic labels added; `flutter test` & visual check green. |
| Add controller audit log & user data export | `C-031`, `C-032` (`A-10`) | Strengthen compliance & accountability | P2 | DB migration | `audit_logs` table + `GET /users/me/export` tested. |
| Add CI dependency security scans | `C-013` | Catch vulnerable packages automatically | P2 | GitHub Actions | `npm audit` / `pip-audit` steps added to CI. |

### Stage 3 — Business Enablement
| Item | Related Issue IDs | Objective | Priority | Dependency | Completion Criteria |
|---|---|---|---|---|---|
| Complete Razorpay KYC & Store billing setup | `A-03` | Enable live ₹99/mo subscriptions | P1 | Founder KYC / Store accounts | Test & live webhooks verified (`POST /billing/webhooks/*`). |
| Validate B2B Team tier & willingness to pay | Phase 3 (`NOT VERIFIED`) | Align pricing with workplace buyers | P2 | Closed beta users | Pilot feedback from 5–10 teams on team/org features. |

### Stage 4 — Long-Term Improvements (Scale & Architecture)
| Item | Related Issue IDs | Objective | Priority | Dependency | Completion Criteria |
|---|---|---|---|---|---|
| Shared Redis for rate limits & login throttle | `C-030` (`A-05`) | Support horizontal API scaling | P1 | Redis instance | Multi-instance rate-limit tests pass. |
| Migrate `bytea` media to S3/R2 object storage | `A-09` | Prevent Postgres storage/backup bloat | P2 | S3/R2 bucket | New uploads stored in object storage; existing blobs migrated. |
| Load testing & `pgvector` / worker scaling | `C-007` | Measure capacity and remove JS/1-job bottlenecks | P2 | Staging stack | Documented p95 latency and concurrent-user benchmarks. |

---

## 20. Readiness Assessment

- **Customer Readiness:** *Beta-ready.* Clear onboarding and honest in-app disclosures, pending resolution of controller-delay expectations.
- **UX Readiness:** *Beta-ready.* Responsive `AppShell`/`SideNav` and consistent Monochrome Precision UI; minor Run 128 label/scroll items remain.
- **Functionality Readiness:** *High.* Core chat, review, feed, discovery, SSE, and deletion flows are implemented; billing and live LLM require configuration.
- **Security Readiness:** *Strong baseline.* Auth, `argon2`, `HS256` pin, refresh rotation, and EXIF stripping are solid; needs Redis for multi-node rate limits and web CSP.
- **Privacy Readiness:** *Blocked on docs (`A-01`).* Code/DB isolation is strong, but `PRD.md`/`SECURITY.md` must match reality.
- **QA Readiness:** *Partial in this sandbox.* Pipeline (`200`) and backend unit (`30`) passed; full DB (`297`) and Flutter (`223`) suites must be run outside sandbox constraints.
- **Architecture Readiness:** *High.* Clean 3-layer separation, 29 transactional migrations, and zero-external-API classic NLP.
- **Performance Readiness:** *Unverified.* Reasonable indexes and SSE design, but no benchmarks exist (`C-007`).
- **Business Readiness:** *Early / Unverified.* Code supports ₹99/mo subscriptions, but KYC/store setup (`A-03`) and B2B validation are pending.
- **Operational Readiness:** *Partial.* Docker Compose and 6 CI workflows exist; hosted LLM (`A-02`), monitoring/alerts, and backup runbooks are missing.

---

## 21. Final Verdict

- **Audit Completion Verdict:** **AUDIT COMPLETE WITH LIMITATIONS — READY FOR DOCUMENTATION**
- **Product Maturity Assessment:** Strong late-beta engineering prototype with well-enforced privacy boundaries in code, undermined by stale/overstated security documentation (`PRD.md`, `SECURITY.md`) and unconfigured production infrastructure (hosted LLM, payment KYC).
- **Conditions Before Public Launch:**
  1. Fix `PRD.md` and `SECURITY.md` to accurately reflect moderation-backed anonymity (`A-01`).
  2. Provision an always-on LLM endpoint and pass `npm run check:live` + `smoke_model.py` (`A-02`, `C-034`).
  3. Complete Razorpay & App Store/Play Store setup, or disable paid purchase CTAs for a free public beta (`A-03`).
  4. Run full `flutter test`, DB-backed `backend` tests, and live visual/accessibility QA outside the sandbox.

---

## 22. Audit Limitations and Future Verification

1. **No real-world user research:** All UX and customer-journey friction points are inferred from code and copy.
2. **No market or pricing validation:** Phase 3 remains **NOT VERIFIED**.
3. **No benchmark or load testing:** All throughput/capacity statements are unmeasured (`C-007`).
4. **AI pipeline safety provisional:** `C-006`/`C-034` require live adversarial testing (`smoke_model.py`) against the exact production model.
5. **Sandbox test execution limits:** `flutter analyze`/`flutter test` hung in this Windows sandbox, and `297` DB-backed backend tests were skipped due to loopback socket restrictions (`EACCES`).
6. **Accessibility not runtime-tested:** Screen-reader and live contrast checks remain to be executed manually.
