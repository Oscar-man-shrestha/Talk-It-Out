# Talk It Out: Stitch prompt for the whole app

How to use this:
1. Paste **Part A (the master brief)** into Stitch first, as the project's design brief.
2. Then generate the screens one at a time. For each one, paste the master brief's one-line reminder plus that screen's block from **Part B**. Stitch does better one screen at a time than with 30 at once.
3. Generate each screen at mobile size (390 × 844). Then ask for a desktop variant (1440 × 900, with a left sidebar) of the main tabs.

---

## Part A: master brief (paste first)

> Design a mobile-first app called **Talk It Out**, a collaboration platform for groups: teams, classes, clubs and project groups. Its key idea is **safe, honest messages**. A contributor writes a message, an AI rewrites it into a calm, constructive tone, and the group's **controller** (moderator) reviews the rewrite. The rewrite is published to the group chat only if the controller accepts it. A contributor can send **anonymously**: the group sees "Anonymous user", while the controller still sees who sent it. The app also has a public **Feed** of posts (always shown with the author's name) and a **Premium** plan.
>
> **Visual style: "Bold monochrome", precise, premium, calm.**
> - Colors:
>   - Canvas `#FFFFFF`, with soft sections in `#FAFAFA`.
>   - Borders `#E4E4E7`.
>   - Primary text `#09090B`, secondary text `#71717A`.
>   - Primary buttons are solid black with white text.
>   - Status colors are muted: pending amber, accepted green, rejected red, each as a small pill.
>   - Gold `#C9A227` is used **only** for Premium.
> - Top-level tabs open with a **black hero header**: a large white title, a short subtitle, two soft blurred glows (white at 8% opacity), and a 28px rounded bottom edge.
> - Inner screens use a **compact black app bar** with a rounded bottom, a white back arrow and a white title.
> - Cards are white with 18–20px radius, a 1px `#E4E4E7` border and a very soft shadow. Buttons have 12px radius and are 52px tall. Inputs are 52px tall with 12px radius and a light fill.
> - Font: **Inter**. Titles 28–34 bold with tight letter spacing, section headers 17 semibold, body 15, captions 13 in secondary gray.
> - Icons: **Phosphor** regular (outline). Use the fill style only for the selected bottom-nav item.
> - Bottom navigation has 4 items: **Groups, Feed, Alerts, Profile**. The selected item is a **black pill** with a white icon and label. Alerts shows a small unread-count badge.
> - Generous spacing on an 8pt grid, 20px side padding, and a minimum 48px tap target.
> - Motion feel: gentle fade and slide-up for lists, a soft scale on press, skeleton shimmer while loading.
> - Every screen needs a **loading** (skeleton), **empty** (friendly line plus one action), **error** (human-readable message plus Retry) and **success** state.
>
> **Product rules the design must respect (never break these):**
> 1. Group chat shows only the **published rewrite**. There is never a "show original", "see real text" or "reveal sender" control anywhere.
> 2. An anonymous message's sender reads exactly **"Anonymous user"** with a neutral, faceless avatar.
> 3. In the composer, the **"Anonymous message" checkbox sits immediately before the Send button**. Right beside it, always visible, is the line: *"Anonymous messages are hidden from the group but visible to the controller."*
> 4. The controller sees **Accept** and **Reject** only. There is no edit-the-rewrite field and no rejection-reason field.
> 5. The Feed has **no anonymity**: the author's name and avatar always show.
> 6. Sending a message never shows it in the chat right away. It goes to "My messages" with a **Pending** pill.
> 7. "Relevance" hints for the controller are advisory only. They are a small gray note, never an auto-hide or auto-reject.
> 8. Do not design auto-approve, deputies, bulk approve, audit logs, timers or controller transfer.

---

## Part B: screen prompts (one at a time)

Start each one with: *"Using the Talk It Out bold monochrome system from the brief, design:"*

### 1. Splash / loading
A black screen with the centered Talk It Out wordmark: a white speech-bubble mark plus the name. A thin white progress line sits beneath it, and soft glows are in the background.

### 2. Welcome (first-time experience)
One scrolling screen for brand-new users:
- **Hero:** "Say it honestly. Keep it kind." with a subline about AI rewriting and controller review.
- **How it works:** a three-step strip — "You write", then "AI rewrites calmly", then "Controller approves". Each step has a Phosphor icon.
- **Three large choice cards:**
  - "Join a group with a code or link";
  - "Create a group";
  - "Explore the public feed".
- **Actions:** a black **Continue** button at the bottom, and a text "Skip" at the top right.

### 3. Login
- **Top:** a black hero with the logo and "Welcome back".
- **White card:**
  - Email and Password fields; the password has a show/hide eye.
  - A "Forgot password?" link on the right.
  - A black **Sign in** button.
  - An "or" divider, then a white **Continue with Google** button with a 1px border and the Google G.
- **Saved accounts:** a small row of avatar chips for quick switching.
- **Bottom:** "New here? Create an account".

### 4. Register
The same frame as Login, with Name, Email, Password (with a strength hint) and Confirm password fields. Inline validation appears as gray helper text that turns red on error. There is a black **Create account** button and the Google button. At the bottom, small text reads "By continuing you agree to the Terms and Privacy Policy", with both as links.

### 5. Forgot password (OTP flow, 3 steps)
A step indicator (1 · 2 · 3):
- **Step 1:** Email, then "Send code".
- **Step 2:** a 6-box OTP input, a "Resend in 0:45" timer and "Verify".
- **Step 3:** New password and confirm, then "Reset password".
- **Success:** a check animation and "Back to sign in".

### 6. Interest picker
Title "What are you into?". A search field leads into a wrapping grid of rounded chips, each with an icon (Design, NLP, Startups, Music, Exams…). Selected chips turn black with white text. A counter reads "3 selected". There is a sticky black **Continue** button.

### 7. Groups (tab home)
- **Header:** a black hero titled "Groups", with search and "+" icons.
- **Row:** "Join with code".
- **Group cards:**
  - group avatar, group name and a one-line agenda;
  - a role chip ("Controller" or "Contributor");
  - the last activity time;
  - an unread dot;
  - for controllers, a small pending-review count pill.
- **Premium promo:** a subtle gold-outlined card at the bottom.
- **Empty state:** an illustration, "No groups yet", and two buttons: "Create a group" and "Join with code". Hide the floating button when the list is empty.

### 8. Create group
A compact black bar titled "New group". Fields:
- group name;
- agenda (multiline, with a 500-character counter);
- a template picker of horizontal cards (Study group, Team retro, Club; the Premium ones carry a gold badge);
- an optional cover.

The bottom has a black **Create group** button. Make it clear that the creator becomes the controller.

### 9. Group chat (contributor view)
- **Chat header:** a black rounded bar with the group avatar, name and "12 members", plus info and members icons.
- **Messages:** bubbles show only published rewrites. Each bubble shows the sender name and avatar, or **"Anonymous user"** with a faceless avatar. They also show the time, emoji reactions and a reply preview. Add day separators and a "Catch up: 8 new since you left" pill.
- **Composer, bottom to top:**
  - the text field with an attach icon and an emoji icon;
  - a tone hint chip ("Sounds tense, the AI will soften it");
  - the row **[☐ Anonymous message] [Send ➤]**, with the checkbox immediately before Send;
  - the disclosure line in small gray text directly next to or under the checkbox: "Anonymous messages are hidden from the group but visible to the controller."
- **After sending:** a toast reads "Sent for review. You'll be notified when it's approved." The message does **not** appear in the chat.

### 10. Group chat (controller view)
The same chat with **no composer**. A sticky banner at the top reads "3 messages waiting for review", with a black **Review** button.

### 11. My messages
A list of the user's own sent messages. Each row shows only the date, the group and a status pill (Pending / Accepted / Rejected). It shows **no message text** and **no rejection reason**. There are filter chips (All, Pending, Accepted, Rejected).

### 12. Review queue (controller only)
A list of cards, each showing:
- the sender (the real name, plus an "Sent anonymously" tag if they chose it);
- the time;
- a two-line preview of the AI rewrite;
- a small gray advisory "Relevance: low" note where it applies.

The empty state reads "All caught up".

### 13. Review detail (controller only)
- **Two stacked panels:** "Original (only you can see this)" in a light gray panel, and "AI rewrite (what the group will see)" in a white card with a subtle black left border.
- **Tags:** small chips for the tone and the rewrite reasons.
- **Bottom bar:** two large buttons, a white **Reject** with a border and a black **Accept & publish**.
- **Leave out:** an edit field, a reason field and a timer.

### 14. Group info
- **Header:** a large group avatar and the name.
- **Agenda:** shown in a card.
- **Invite:** an "Invite link" card with copy and share buttons and a QR code.
- **Members preview:** a row of avatars plus "See all".
- **Insights:** an entry with a gold Premium badge.
- **Settings:** a chat theme picker and notifications.
- **Leave group:** in red at the bottom.

### 15. Members
Search, then a list of members with avatar, name, @handle and a role chip. For the controller, each row has a "⋯" menu (remove). There is an **Add members** button that opens a bottom sheet with search-by-handle, recent people and a pending-invitations section with a "Pending" pill.

### 16. Invite sheet / Join group
- **Invite sheet:** a bottom sheet with the invite code in large monospace text, plus Copy, Share and QR.
- **Join screen** (`/join/CODE`): a group preview card (name, agenda, member count) and a black **Join group** button.

### 17. Group insights (Premium)
A compact bar with a gold Premium badge. It shows:
- stat cards: messages over 14 days, accepted, pending, rejected, and the median review time;
- a small bar chart of daily messages;
- a top-words list.

For groups under 5 members, show a note: "Breakdowns are hidden in small groups to protect anonymity." Non-premium users see a blurred teaser with an **Unlock with Premium** button.

### 18. Feed (tab home)
- **Header:** a black hero titled "Feed", with topic filter chips under it (For you, Following, plus topics).
- **Post cards:**
  - author avatar, name, @handle and time (**always shown**);
  - title, body and an optional image;
  - like (double-tap heart animation), comment count, save and share.
- **Floating button:** a black floating "+" that opens New post.

### 19. Post detail
The full post, then a likers row ("Liked by Priya and 12 others"), then comments with a reply field at the bottom. For the post's author only, there is a **"Create group from this post"** button with a black outline.

### 20. New post
Fields: title, a topic picker and a body with a character counter. There is an optional image and a black **Post** button. A note reads "Posts are public and show your name."

### 21. Alerts (notifications)
- **Header:** a black hero titled "Alerts", with "Mark all read".
- **List:** grouped by Today / Earlier. Each row has an icon, one line of plain copy and the time, and unread rows get a dot and a soft gray background. Example copy: "Your message in NLP notes was accepted", "Your message was not approved", "Priya invited you to Dashboard improvements" with inline Accept/Decline.
- **Leave out:** a reason text.
- **Empty state:** "You're all caught up".

### 22. Profile (tab home)
- **Header:** a black hero with a large avatar, name, @handle and a short bio.
- **Edit profile:** a button.
- **Stats row:** groups, posts and followers.
- **Premium card:** gold if active, otherwise an upsell.
- **Rows:** Saved posts, Starred messages, Chat theme, Settings, Help & legal, Log out.

### 23. Person profile (another user)
An avatar, name, handle and bio, with **Follow** and Message buttons. It shows their public posts and a "⋯" menu with Block and Report.

### 24. Settings
Grouped list sections:
- **Account:** email, password and linked Google.
- **Notifications:** toggles.
- **Privacy:** blocked users and personalization.
- **Appearance:** chat theme.
- **About:** terms, privacy and version.
- **Delete account:** in red.

### 25. Starred messages / Saved posts
Simple lists of starred chat messages (published text only) and saved posts. The empty state includes an icon.

### 26. Chat theme
A preview of a chat with a wallpaper grid underneath to choose from (plain, dots, gradient; the Premium ones carry a gold lock) and a bubble-color picker.

### 27. Premium
- **Top:** a light bar (not black), with a gold crown hero and the line "Talk It Out Premium".
- **Free beta card (on top, when offered):** "Try Premium free for 30 days", with a gold-outlined card and a **Start free beta** button. Note: "No payment needed. Once per account."
- **Compare:** plan comparison with Free and Premium columns and checkmarks (insights, templates, chat themes, priority rewrites).
- **Price card:** "₹99 / month" with a black **Subscribe** button. When payments aren't open yet, show the line "Paid plans open soon. Until then, try Premium free in the beta."
- **"How you pay":** an explainer.
- **Small print:** the disclosures, Terms and Privacy links, and **Restore purchases**.
- **Active state:** "You have Premium", with "Free beta until 28 Dec 2026" when on the beta.

### 28. Legal page
A clean, readable long-form text page (Terms / Privacy) with a compact bar, a 17/26 line height, section headers and a "Last updated" caption.

### 29. Blocked users
A list with avatar, name and an "Unblock" text button. The empty state reads "You haven't blocked anyone".

### 30. Global states (one board)
A component sheet showing:
- skeleton cards;
- the empty state pattern;
- the error state with Retry;
- toast/snackbar;
- confirm dialog;
- bottom sheet;
- status pills (Pending amber, Accepted green, Rejected red);
- role chips;
- the Premium gold badge;
- avatar variants (photo, initials, Anonymous user);
- buttons (primary black, secondary white with border, text, destructive).

### 31. Desktop / tablet layout
For screens 1000px and wider: a left sidebar (logo, Groups, Feed, Alerts, Profile; the selected item is a black pill). The content stays centered with comfortable margins. On desktop, Groups shows the list and the chat side by side.

---

## Test content to use in mockups
- User **Priya Sharma** (@priya): a contributor in "Making NLP notes" and the controller of "Dashboard improvements".
- Other members: Rahul, Aisha, Kabir.
- Groups:
  - "Making NLP notes" — agenda: "Share and polish lecture notes for the NLP course".
  - "Dashboard improvements" — agenda: "Ideas to make the team dashboard faster and clearer".
- An example rewrite: *original* "This dashboard is useless and nobody fixes anything." becomes *rewrite* "The dashboard is hard to use right now. Could we prioritize a few fixes this sprint?"
