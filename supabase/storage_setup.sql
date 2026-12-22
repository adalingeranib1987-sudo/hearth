-- ============================================================================
-- Hearth — Supabase Storage Buckets & RLS Policies
-- Run in Supabase Dashboard -> SQL Editor AFTER migrations 0001-0006.
-- (Included automatically at the end of supabase/full_setup.sql.)
-- ============================================================================

-- 1. Create public-read buckets with strict file size & MIME limits
INSERT INTO storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
VALUES
  (
    'avatars',
    'avatars',
    true,
    2097152, -- 2 MB
    ARRAY['image/jpeg', 'image/png', 'image/webp']
  ),
  (
    'community-covers',
    'community-covers',
    true,
    4194304, -- 4 MB
    ARRAY['image/jpeg', 'image/png', 'image/webp']
  )
ON CONFLICT (id) DO UPDATE
SET
  public = EXCLUDED.public,
  file_size_limit = EXCLUDED.file_size_limit,
  allowed_mime_types = EXCLUDED.allowed_mime_types;

-- 2. Reset policies idempotently
DROP POLICY IF EXISTS "avatars_public_read" ON storage.objects;
DROP POLICY IF EXISTS "avatars_owner_insert" ON storage.objects;
DROP POLICY IF EXISTS "avatars_owner_update" ON storage.objects;
DROP POLICY IF EXISTS "avatars_owner_delete" ON storage.objects;

DROP POLICY IF EXISTS "community_covers_public_read" ON storage.objects;
DROP POLICY IF EXISTS "community_covers_mod_insert" ON storage.objects;
DROP POLICY IF EXISTS "community_covers_mod_update" ON storage.objects;
DROP POLICY IF EXISTS "community_covers_mod_delete" ON storage.objects;

-- 3. Avatars bucket policies (users manage only their own <auth.uid()>/... path)
CREATE POLICY "avatars_public_read"
  ON storage.objects FOR SELECT
  USING (bucket_id = 'avatars');

CREATE POLICY "avatars_owner_insert"
  ON storage.objects FOR INSERT
  TO authenticated
  WITH CHECK (
    bucket_id = 'avatars'
    AND (storage.foldername(name))[1] = auth.uid()::text
  );

CREATE POLICY "avatars_owner_update"
  ON storage.objects FOR UPDATE
  TO authenticated
  USING (
    bucket_id = 'avatars'
    AND (storage.foldername(name))[1] = auth.uid()::text
  )
  WITH CHECK (
    bucket_id = 'avatars'
    AND (storage.foldername(name))[1] = auth.uid()::text
  );

CREATE POLICY "avatars_owner_delete"
  ON storage.objects FOR DELETE
  TO authenticated
  USING (
    bucket_id = 'avatars'
    AND (storage.foldername(name))[1] = auth.uid()::text
  );

-- 4. Community covers bucket policies (<community_id>/... managed by community mods/admins)
CREATE POLICY "community_covers_public_read"
  ON storage.objects FOR SELECT
  USING (bucket_id = 'community-covers');

CREATE POLICY "community_covers_mod_insert"
  ON storage.objects FOR INSERT
  TO authenticated
  WITH CHECK (
    bucket_id = 'community-covers'
    AND (storage.foldername(name))[1] ~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'
    AND (
      public.is_community_moderator(((storage.foldername(name))[1])::uuid, auth.uid())
      OR public.is_platform_admin()
    )
  );

CREATE POLICY "community_covers_mod_update"
  ON storage.objects FOR UPDATE
  TO authenticated
  USING (
    bucket_id = 'community-covers'
    AND (storage.foldername(name))[1] ~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'
    AND (
      public.is_community_moderator(((storage.foldername(name))[1])::uuid, auth.uid())
      OR public.is_platform_admin()
    )
  )
  WITH CHECK (
    bucket_id = 'community-covers'
    AND (storage.foldername(name))[1] ~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'
    AND (
      public.is_community_moderator(((storage.foldername(name))[1])::uuid, auth.uid())
      OR public.is_platform_admin()
    )
  );

CREATE POLICY "community_covers_mod_delete"
  ON storage.objects FOR DELETE
  TO authenticated
  USING (
    bucket_id = 'community-covers'
    AND (storage.foldername(name))[1] ~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'
    AND (
      public.is_community_moderator(((storage.foldername(name))[1])::uuid, auth.uid())
      OR public.is_platform_admin()
    )
  );
