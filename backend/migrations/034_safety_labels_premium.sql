-- Run 149: a stronger safety pipeline, more labels and topics, account
-- reports, and new Premium extras (API.md 85-90).

-- More labels, plus "other" (API.md 82).
ALTER TABLE posts DROP CONSTRAINT IF EXISTS posts_kind_check;
ALTER TABLE posts ADD CONSTRAINT posts_kind_check CHECK (kind IN (
  'discussion', 'doubt', 'help', 'collab', 'work',
  'resource', 'feedback', 'event', 'idea', 'other'
));

-- More topics, plus "other" with the author's own words (API.md 42).
ALTER TABLE posts DROP CONSTRAINT IF EXISTS posts_topic_check;
ALTER TABLE posts ADD CONSTRAINT posts_topic_check CHECK (
  topic IS NULL OR topic IN (
    'workplace_policy', 'engineering', 'leadership', 'compensation', 'safety', 'culture',
    'career', 'academics', 'projects', 'ai_ml', 'startups', 'design', 'campus', 'wellbeing',
    'other'
  )
);
ALTER TABLE posts
  ADD COLUMN topic_label text CHECK (topic_label IS NULL OR char_length(topic_label) BETWEEN 2 AND 40);

-- Strikes: one row per serious safety violation (hate speech, threats,
-- spam, scams, promotion of harmful things), recorded by category only:
-- never the text. Enough strikes suspend, then ban, the account.
CREATE TABLE user_strikes (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id uuid NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  category text NOT NULL CHECK (category IN (
    'hate_speech', 'threat', 'spam', 'scam', 'harmful_promotion', 'sexual', 'reported'
  )),
  source text NOT NULL CHECK (source IN ('post', 'comment', 'message', 'profile', 'reports')),
  created_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX user_strikes_user_idx ON user_strikes (user_id, created_at DESC);

ALTER TABLE users
  ADD COLUMN suspended_until timestamptz,
  ADD COLUMN banned_at timestamptz,
  ADD COLUMN ban_reason text CHECK (ban_reason IS NULL OR char_length(ban_reason) <= 60);

-- Reporting an account (API.md 86).
CREATE TABLE user_reports (
  user_id uuid NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  reporter_id uuid NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  reason text NOT NULL CHECK (
    reason IN ('spam', 'harassment', 'hate', 'fake', 'harmful', 'other')
  ),
  created_at timestamptz NOT NULL DEFAULT now(),
  PRIMARY KEY (user_id, reporter_id),
  CHECK (user_id <> reporter_id)
);
CREATE INDEX user_reports_user_idx ON user_reports (user_id);

-- Comment reports gain a reason (older rows: "other").
ALTER TABLE comment_reports
  ADD COLUMN reason text NOT NULL DEFAULT 'other' CHECK (
    reason IN ('spam', 'harassment', 'hate', 'self_harm', 'misinformation', 'other')
  );

-- Premium: profile views, like LinkedIn (API.md 88). One row per viewer
-- per day; only the profile owner, with Premium, sees who viewed.
CREATE TABLE profile_views (
  profile_id uuid NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  viewer_id uuid NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  day date NOT NULL DEFAULT current_date,
  viewed_at timestamptz NOT NULL DEFAULT now(),
  PRIMARY KEY (profile_id, viewer_id, day),
  CHECK (profile_id <> viewer_id)
);
CREATE INDEX profile_views_profile_idx ON profile_views (profile_id, viewed_at DESC);

-- Premium: pin one of your posts to the top of your profile, like X.
ALTER TABLE users
  ADD COLUMN pinned_post_id uuid REFERENCES posts(id) ON DELETE SET NULL;

-- Premium Labs (API.md 89): early-access features and ideas members vote on.
CREATE TABLE feature_ideas (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  author_id uuid REFERENCES users(id) ON DELETE SET NULL,
  title text NOT NULL CHECK (char_length(title) BETWEEN 4 AND 80),
  detail text NOT NULL DEFAULT '' CHECK (char_length(detail) <= 500),
  status text NOT NULL DEFAULT 'idea' CHECK (status IN ('idea', 'planned', 'in_labs', 'shipped')),
  created_at timestamptz NOT NULL DEFAULT now()
);
CREATE TABLE feature_votes (
  idea_id uuid NOT NULL REFERENCES feature_ideas(id) ON DELETE CASCADE,
  user_id uuid NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  created_at timestamptz NOT NULL DEFAULT now(),
  PRIMARY KEY (idea_id, user_id)
);

INSERT INTO feature_ideas (title, detail, status) VALUES
  ('Voice notes in groups', 'Send a short voice note; it is transcribed and rewritten like any message.', 'in_labs'),
  ('Study rooms', 'Live rooms where a group works together with a shared timer.', 'planned'),
  ('Events and RSVPs', 'Post a meetup or hackathon and let people RSVP.', 'planned'),
  ('Stories', 'Share a short daily update that disappears after 24 hours.', 'idea'),
  ('Polls in the feed', 'Ask the community a quick poll question.', 'idea'),
  ('Mentor matching', 'Get matched with a senior from your branch for advice.', 'idea');
