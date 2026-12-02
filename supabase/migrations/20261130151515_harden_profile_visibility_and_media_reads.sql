-- Do not expose the object listing for the public profile-media bucket.
-- Public bucket objects remain fetchable by their known public URL.
drop policy if exists profile_media_public_read on storage.objects;

-- Hide profile rows across either side of a block relationship.
drop policy if exists "Authenticated users can view profiles" on public.profiles;
create policy "Authenticated users can view unblocked profiles" on public.profiles
for select to authenticated
using (id = (select auth.uid()) or not public.is_blocked_between(id));
