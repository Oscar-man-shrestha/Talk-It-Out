-- Run 145: post labels, custom interests (API.md 82-84).

-- What a public post is for, so students can find the right ones:
-- a doubt to clear, a request for help, a call to collaborate, or work
-- (internships, jobs, gigs). Existing posts are plain discussions.
ALTER TABLE posts
  ADD COLUMN kind text NOT NULL DEFAULT 'discussion'
    CHECK (kind IN ('discussion', 'doubt', 'help', 'collab', 'work'));
CREATE INDEX posts_kind_idx ON posts (kind, created_at DESC);

-- Interests in the member's own words ("Rust", "GATE prep", "robotics"),
-- next to the fixed list. They steer For You through the post text.
CREATE TABLE user_custom_interests (
  user_id uuid NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  phrase text NOT NULL CHECK (char_length(phrase) BETWEEN 2 AND 40),
  created_at timestamptz NOT NULL DEFAULT now()
);
CREATE UNIQUE INDEX user_custom_interests_unique ON user_custom_interests (user_id, lower(phrase));
