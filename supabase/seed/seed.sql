-- ============================================================================
-- Hearth Seed Data (Idempotent)
-- Safe to run multiple times without duplicating rows or errors.
-- ============================================================================

-- ----------------------------------------------------------------------------
-- 16 Curated Interest Topics across 8 Categories
-- ----------------------------------------------------------------------------
INSERT INTO public.topics (slug, name, category, description, icon, is_active)
VALUES
  -- Arts & Film
  ('independent-film', 'Independent Film', 'Arts & Film', 'Discussions on world cinema, indie directors, and festival picks.', 'film', true),
  ('photography-visual-arts', 'Photography & Visual Arts', 'Arts & Film', 'Composition, analog craft, sketching, and visual storytelling.', 'camera', true),

  -- Science & Tech
  ('open-source-engineering', 'Open Source & Engineering', 'Science & Tech', 'Software craftsmanship, systems thinking, and humane technology.', 'code', true),
  ('astronomy-earth-science', 'Astronomy & Earth Science', 'Science & Tech', 'Stargazing, space exploration, climate science, and natural history.', 'telescope', true),

  -- Languages & Culture
  ('language-exchange', 'Language Exchange', 'Languages & Culture', 'Small-group conversational practice in a welcoming space.', 'languages', true),
  ('world-history-culture', 'World History & Culture', 'Languages & Culture', 'Cultural traditions, folklore, and historical perspectives.', 'globe', true),

  -- Outdoors
  ('hiking-trail-craft', 'Hiking & Trail Craft', 'Outdoors', 'Day hikes, backpacking gear, Leave No Trace, and trail stories.', 'mountain', true),
  ('urban-gardening-nature', 'Urban Gardening & Nature', 'Outdoors', 'Balcony herbs, native pollinators, foraging basics, and birdwatching.', 'sprout', true),

  -- Books & Ideas
  ('contemporary-fiction', 'Contemporary Fiction', 'Books & Ideas', 'Thoughtful book club chats on novels, short stories, and essays.', 'book-open', true),
  ('philosophy-ethics', 'Philosophy & Ethics', 'Books & Ideas', 'Curious, respectful dialogue on everyday ethics and classic ideas.', 'compass', true),

  -- Food & Craft
  ('home-cooking-baking', 'Home Cooking & Baking', 'Food & Craft', 'Sourdough, regional recipes, fermentation, and kitchen tips.', 'chef-hat', true),
  ('woodworking-makers', 'Woodworking & Makers', 'Food & Craft', 'Hand tools, ceramics, fiber arts, and making things to last.', 'hammer', true),

  -- Wellness
  ('mindfulness-reflection', 'Mindfulness & Reflection', 'Wellness', 'Calm check-ins, journaling habits, and restorative routines.', 'heart', true),
  ('movement-everyday-fitness', 'Movement & Everyday Fitness', 'Wellness', 'Running, mobility, climbing, and sustainable active living.', 'activity', true),

  -- Music
  ('acoustic-songwriting', 'Acoustic & Songwriting', 'Music', 'Unplugged sessions, lyric workshops, and instrument chat.', 'guitar', true),
  ('vinyl-music-discovery', 'Vinyl & Music Discovery', 'Music', 'Album listening clubs, jazz, ambient, and global soundscapes.', 'music', true)
ON CONFLICT (slug) DO UPDATE
  SET name = EXCLUDED.name,
      category = EXCLUDED.category,
      description = EXCLUDED.description,
      icon = EXCLUDED.icon,
      is_active = EXCLUDED.is_active,
      updated_at = now();

-- ----------------------------------------------------------------------------
-- Current Platform Guidelines (v1.0.0)
-- ----------------------------------------------------------------------------
-- Ensure no conflicting current version exists before upserting v1.0.0
UPDATE public.guidelines_documents
SET is_current = false,
    updated_at = now()
WHERE version <> '1.0.0'
  AND is_current = true;

INSERT INTO public.guidelines_documents (version, title, body_markdown, published_at, is_current)
VALUES (
  '1.0.0',
  'Hearth Community Guidelines',
  E'## Welcome to Hearth\n\nHearth is a calm, consent-first space for interest-based conversation. By participating in communities and live rooms, you agree to uphold these core standards:\n\n1. **Respect & Kindness:** Treat every member with dignity. Harassment, hate speech, intimidation, personal attacks, and persistent unwanted contact are strictly prohibited.\n2. **Zero Tolerance for Unsolicited Exposure or Explicit Content:** Live video rooms and community spaces must remain safe for everyone. Non-consensual sexual content, nudity, or graphic violence will result in immediate removal and permanent suspension.\n3. **Privacy & Consent First:** Do not record, screenshot, or redistribute conversations or another member''s likeness without explicit permission from everyone involved. Respect each member''s invitation and privacy settings.\n4. **Stay Authentic & On-Topic:** Impersonation, spam, scams, and disruptive behavior undermine community trust. Keep rooms focused on shared interests and follow host moderation.\n5. **Moderation & Reporting:** Community hosts and platform moderators may mute, remove, or ban participants to keep spaces welcoming. If you witness harmful behavior, use the in-app Report button or block the user immediately — blocks take effect instantly in both directions.\n\nThank you for helping keep Hearth warm, safe, and welcoming.',
  now(),
  true
)
ON CONFLICT (version) DO UPDATE
  SET title = EXCLUDED.title,
      body_markdown = EXCLUDED.body_markdown,
      is_current = true,
      updated_at = now();
