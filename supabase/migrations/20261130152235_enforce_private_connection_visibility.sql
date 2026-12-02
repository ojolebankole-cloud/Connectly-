-- Keep accepted follow graph details private when either account is private.
drop policy if exists follows_read_participants_or_accepted on public.user_follows;
create policy follows_read_participants_or_accepted on public.user_follows
for select to authenticated using (
  follower_id = (select auth.uid())
  or followed_id = (select auth.uid())
  or (
    status = 'accepted'
    and not exists (
      select 1 from public.profiles p
      where p.id in (follower_id, followed_id) and p.is_private
    )
  )
);
