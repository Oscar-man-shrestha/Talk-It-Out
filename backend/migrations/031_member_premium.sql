-- Premium for every member (Run 133, docs/superpowers/specs/2026-11-28-premium-for-everyone-design.md).

-- Writing coach: a preview may ask for a tone other than the author's
-- saved one. Named drafts only: anonymous messages always use the default
-- tone, so their wording can never hint at who wrote them.
ALTER TABLE raw_messages
  ADD COLUMN preview_tone text
    CHECK (preview_tone IN ('professional', 'direct', 'socratic', 'empathetic'));
ALTER TABLE raw_messages
  ADD CONSTRAINT raw_messages_tone_named CHECK (preview_tone IS NULL OR NOT is_anonymous);

-- Schedule send: a draft held until send_at, then submitted as a normal
-- message (rewrite, then controller review). Never published directly.
CREATE TABLE scheduled_messages (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  group_id uuid NOT NULL REFERENCES groups(id) ON DELETE CASCADE,
  author_id uuid NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  text text NOT NULL,
  is_anonymous boolean NOT NULL DEFAULT false,
  send_at timestamptz NOT NULL,
  sent_message_id uuid REFERENCES raw_messages(id) ON DELETE SET NULL,
  status text NOT NULL DEFAULT 'scheduled'
    CHECK (status IN ('scheduled', 'sent', 'failed')),
  created_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX scheduled_messages_due_idx ON scheduled_messages (send_at) WHERE status = 'scheduled';
CREATE INDEX scheduled_messages_author_idx ON scheduled_messages (author_id, send_at);

-- Remind me about a published message.
CREATE TABLE reminders (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id uuid NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  group_id uuid NOT NULL REFERENCES groups(id) ON DELETE CASCADE,
  published_message_id uuid NOT NULL REFERENCES published_messages(id) ON DELETE CASCADE,
  remind_at timestamptz NOT NULL,
  done_at timestamptz,
  created_at timestamptz NOT NULL DEFAULT now(),
  UNIQUE (user_id, published_message_id)
);
CREATE INDEX reminders_due_idx ON reminders (remind_at) WHERE done_at IS NULL;

-- New notification kinds: a reminder is due; a scheduled message was sent.
ALTER TABLE notifications DROP CONSTRAINT notifications_type_check;
ALTER TABLE notifications ADD CONSTRAINT notifications_type_check CHECK (
  type IN ('message_pending_review', 'message_rejected', 'mentioned', 'question_answered',
           'answer_best', 'group_invitation', 'message_published', 'member_joined',
           'question_liked', 'reminder', 'scheduled_sent')
);
