-- Run 148: give posts made before labels existed a best-guess label, the
-- same rules as src/nlp/postKind.ts (work, collab, help, then any
-- question as a doubt). Only posts still on the default are touched.
UPDATE posts SET kind = CASE
  WHEN (coalesce(title, '') || ' ' || content) ~* '\m(hiring|jobs?|internships?|interns?|vacancy|vacancies|openings?|referrals?|freelance|gigs?|stipend|placements?|salary)\M'
    THEN 'work'
  WHEN (coalesce(title, '') || ' ' || content) ~* '\m(collab|collaborate|collaboration|collaborators?|team ?up|teammates?|co-?founders?|hackathons?|looking for (a|an|someone|somebody|people|partners?|members?)|join (my|our) (team|project))\M'
    THEN 'collab'
  WHEN (coalesce(title, '') || ' ' || content) ~* '\m(help|stuck|urgent|struggling|please assist|need (advice|guidance|support)|not working|error|bug)\M'
    THEN 'help'
  WHEN (coalesce(title, '') || ' ' || content) LIKE '%?%'
    OR coalesce(title, '') ~* '^\s*(how|what|why|when|which|where|who|can|could|should|is|are|does|do|any)\M'
    OR content ~* '^\s*(how|what|why|when|which|where|who|can|could|should|is|are|does|do|any)\M'
    THEN 'doubt'
  ELSE 'discussion'
END
WHERE kind = 'discussion';
