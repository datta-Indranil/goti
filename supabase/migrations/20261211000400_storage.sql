-- GOTI storage buckets and object policies.
--
-- avatars: public-read bucket (profile pictures are shown to other signed-in users and in
-- shared links). Each user may write only inside the folder named after their user id:
--   avatars/<user_id>/avatar-<timestamp>.jpg
--
-- activity-photos: private bucket, added with its policies in Phase 3 together with the
-- photo upload feature.

insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values (
  'avatars',
  'avatars',
  true,
  2 * 1024 * 1024,
  array['image/jpeg', 'image/png', 'image/webp']
)
on conflict (id) do nothing;

create policy avatars_insert_own_folder on storage.objects
  for insert to authenticated
  with check (
    bucket_id = 'avatars'
    and (storage.foldername(name))[1] = (select auth.uid())::text
  );

create policy avatars_update_own_folder on storage.objects
  for update to authenticated
  using (
    bucket_id = 'avatars'
    and (storage.foldername(name))[1] = (select auth.uid())::text
  )
  with check (
    bucket_id = 'avatars'
    and (storage.foldername(name))[1] = (select auth.uid())::text
  );

create policy avatars_delete_own_folder on storage.objects
  for delete to authenticated
  using (
    bucket_id = 'avatars'
    and (storage.foldername(name))[1] = (select auth.uid())::text
  );

-- Listing/reading through the API (public URLs bypass this; the bucket is public).
create policy avatars_select on storage.objects
  for select to authenticated
  using (bucket_id = 'avatars');
