-- Keep the SECURITY DEFINER policy helper outside exposed API schemas.
drop policy if exists follows_create_self on public.user_follows;
drop policy if exists "Authenticated users can view unblocked profiles" on public.profiles;
drop function if exists public.is_blocked_between(uuid);

create schema if not exists private;
revoke all on schema private from public, anon;
grant usage on schema private to authenticated;
create function private.is_blocked_between(target_user_id uuid)
returns boolean language sql stable security definer set search_path = '' as $$
  select exists (
    select 1 from public.user_blocks b
    where (b.blocker_id = (select auth.uid()) and b.blocked_id = target_user_id)
       or (b.blocker_id = target_user_id and b.blocked_id = (select auth.uid()))
  );
$$;
revoke all on function private.is_blocked_between(uuid) from public, anon;
grant execute on function private.is_blocked_between(uuid) to authenticated;

create policy follows_create_self on public.user_follows
for insert to authenticated with check (
  follower_id = (select auth.uid())
  and not private.is_blocked_between(followed_id)
  and status = case when exists (
    select 1 from public.profiles p where p.id = followed_id and p.is_private
  ) then 'pending' else 'accepted' end
);
create policy "Authenticated users can view unblocked profiles" on public.profiles
for select to authenticated
using (id = (select auth.uid()) or not private.is_blocked_between(id));
create index if not exists user_restrictions_restricted_idx
  on public.user_restrictions(restricted_id);
