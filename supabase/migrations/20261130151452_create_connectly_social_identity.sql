-- Connectly Milestone 4: social identity, relationships and profile media.
-- All client access is constrained by RLS; privileged verification is never user-editable.

alter table public.profiles
  add column if not exists cover_path text,
  add column if not exists is_private boolean not null default false,
  add column if not exists is_verified boolean not null default false,
  add column if not exists verified_at timestamptz,
  add column if not exists website text,
  add column if not exists location text;

alter table public.profiles
  add constraint profiles_website_length check (website is null or char_length(website) <= 200),
  add constraint profiles_location_length check (location is null or char_length(location) <= 80);

create table if not exists public.user_follows (
  follower_id uuid not null references public.profiles(id) on delete cascade,
  followed_id uuid not null references public.profiles(id) on delete cascade,
  status text not null default 'accepted' check (status in ('pending','accepted')),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  primary key (follower_id, followed_id),
  constraint user_follows_no_self check (follower_id <> followed_id)
);
create index if not exists user_follows_followed_status_idx on public.user_follows(followed_id, status, created_at desc);
create index if not exists user_follows_follower_status_idx on public.user_follows(follower_id, status, created_at desc);

create or replace function public.guard_follow_update()
returns trigger language plpgsql set search_path = '' as $$
begin
  if new.follower_id is distinct from old.follower_id or new.followed_id is distinct from old.followed_id then
    raise exception 'Follow relationship participants cannot be changed.' using errcode = '42501';
  end if;
  if old.status <> 'pending' or new.status <> 'accepted' then
    raise exception 'Only a pending follow request can be accepted.' using errcode = '42501';
  end if;
  return new;
end;
$$;
drop trigger if exists guard_follow_update on public.user_follows;
create trigger guard_follow_update before update on public.user_follows
for each row execute function public.guard_follow_update();
revoke all on function public.guard_follow_update() from public, anon, authenticated;

create table if not exists public.user_blocks (
  blocker_id uuid not null references public.profiles(id) on delete cascade,
  blocked_id uuid not null references public.profiles(id) on delete cascade,
  created_at timestamptz not null default now(),
  primary key (blocker_id, blocked_id),
  constraint user_blocks_no_self check (blocker_id <> blocked_id)
);
create index if not exists user_blocks_blocked_idx on public.user_blocks(blocked_id, blocker_id);

create table if not exists public.user_restrictions (
  restrictor_id uuid not null references public.profiles(id) on delete cascade,
  restricted_id uuid not null references public.profiles(id) on delete cascade,
  created_at timestamptz not null default now(),
  primary key (restrictor_id, restricted_id),
  constraint user_restrictions_no_self check (restrictor_id <> restricted_id)
);

create table if not exists public.verification_requests (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references public.profiles(id) on delete cascade,
  reason text not null check (char_length(reason) between 20 and 1000),
  status text not null default 'pending' check (status in ('pending','approved','rejected')),
  reviewer_notes text,
  reviewed_at timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
create index if not exists verification_requests_user_created_idx on public.verification_requests(user_id, created_at desc);

-- Keep the verification badge fields under trusted database administration only.
create or replace function public.protect_profile_verification_fields()
returns trigger language plpgsql set search_path = '' as $$
begin
  if current_setting('request.jwt.claim.role', true) in ('authenticated','anon')
     and (new.is_verified is distinct from old.is_verified or new.verified_at is distinct from old.verified_at) then
    raise exception 'Verification status can only be changed by Connectly moderators.' using errcode = '42501';
  end if;
  return new;
end;
$$;
drop trigger if exists protect_profile_verification_fields on public.profiles;
create trigger protect_profile_verification_fields before update on public.profiles
for each row execute function public.protect_profile_verification_fields();
revoke all on function public.protect_profile_verification_fields() from public, anon, authenticated;

-- SECURITY DEFINER helper allows the follow policy to detect blocks in either direction
-- without exposing another person's block list to the caller.
create or replace function public.is_blocked_between(target_user_id uuid)
returns boolean language sql stable security definer set search_path = '' as $$
  select exists (
    select 1 from public.user_blocks b
    where (b.blocker_id = (select auth.uid()) and b.blocked_id = target_user_id)
       or (b.blocker_id = target_user_id and b.blocked_id = (select auth.uid()))
  );
$$;
revoke all on function public.is_blocked_between(uuid) from public, anon;
grant execute on function public.is_blocked_between(uuid) to authenticated;

-- RLS for social graph and moderation relationships.
alter table public.user_follows enable row level security;
alter table public.user_blocks enable row level security;
alter table public.user_restrictions enable row level security;
alter table public.verification_requests enable row level security;

-- Accepted relationships are readable to authenticated users for social counts/lists.
-- Pending requests are visible only to their sender and recipient.
drop policy if exists "follows_read_participants_or_accepted" on public.user_follows;
create policy "follows_read_participants_or_accepted" on public.user_follows
for select to authenticated using (
  status = 'accepted' or follower_id = (select auth.uid()) or followed_id = (select auth.uid())
);
drop policy if exists "follows_create_self" on public.user_follows;
create policy "follows_create_self" on public.user_follows
for insert to authenticated with check (
  follower_id = (select auth.uid())
  and not public.is_blocked_between(followed_id)
  and status = case when exists (select 1 from public.profiles p where p.id = followed_id and p.is_private)
                    then 'pending' else 'accepted' end
);
drop policy if exists "follows_update_recipient_pending" on public.user_follows;
create policy "follows_update_recipient_pending" on public.user_follows
for update to authenticated using (followed_id = (select auth.uid()) and status = 'pending')
with check (followed_id = (select auth.uid()) and status = 'accepted');
drop policy if exists "follows_delete_participant" on public.user_follows;
create policy "follows_delete_participant" on public.user_follows
for delete to authenticated using (follower_id = (select auth.uid()) or followed_id = (select auth.uid()));

drop policy if exists "blocks_read_owner" on public.user_blocks;
create policy "blocks_read_owner" on public.user_blocks for select to authenticated using (blocker_id = (select auth.uid()));
drop policy if exists "blocks_create_owner" on public.user_blocks;
create policy "blocks_create_owner" on public.user_blocks for insert to authenticated with check (blocker_id = (select auth.uid()));
drop policy if exists "blocks_delete_owner" on public.user_blocks;
create policy "blocks_delete_owner" on public.user_blocks for delete to authenticated using (blocker_id = (select auth.uid()));

drop policy if exists "restrictions_read_owner" on public.user_restrictions;
create policy "restrictions_read_owner" on public.user_restrictions for select to authenticated using (restrictor_id = (select auth.uid()));
drop policy if exists "restrictions_create_owner" on public.user_restrictions;
create policy "restrictions_create_owner" on public.user_restrictions for insert to authenticated with check (restrictor_id = (select auth.uid()));
drop policy if exists "restrictions_delete_owner" on public.user_restrictions;
create policy "restrictions_delete_owner" on public.user_restrictions for delete to authenticated using (restrictor_id = (select auth.uid()));

-- A user may submit and read their own verification request; only privileged staff can review it.
drop policy if exists "verification_read_own" on public.verification_requests;
create policy "verification_read_own" on public.verification_requests for select to authenticated using (user_id = (select auth.uid()));
drop policy if exists "verification_submit_own" on public.verification_requests;
create policy "verification_submit_own" on public.verification_requests for insert to authenticated with check (user_id = (select auth.uid()) and status = 'pending' and reviewer_notes is null and reviewed_at is null);

-- Prevent a blocked relationship from lingering after a block is created.
create or replace function public.cleanup_blocked_relationships()
returns trigger language plpgsql security definer set search_path = '' as $$
begin
  delete from public.user_follows f
   where (f.follower_id = new.blocker_id and f.followed_id = new.blocked_id)
      or (f.follower_id = new.blocked_id and f.followed_id = new.blocker_id);
  delete from public.user_restrictions r
   where (r.restrictor_id = new.blocker_id and r.restricted_id = new.blocked_id)
      or (r.restrictor_id = new.blocked_id and r.restricted_id = new.blocker_id);
  return new;
end;
$$;
drop trigger if exists cleanup_blocked_relationships on public.user_blocks;
create trigger cleanup_blocked_relationships after insert on public.user_blocks
for each row execute function public.cleanup_blocked_relationships();
revoke all on function public.cleanup_blocked_relationships() from public, anon, authenticated;

-- Profile media is public-read (profile photos/cover art are public identity assets),
-- while writes/deletes are restricted to a user's own UUID folder.
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('profile-media', 'profile-media', true, 10485760, array['image/jpeg','image/png','image/webp'])
on conflict (id) do update set public = true, file_size_limit = 10485760,
  allowed_mime_types = array['image/jpeg','image/png','image/webp'];

drop policy if exists "profile_media_public_read" on storage.objects;
create policy "profile_media_public_read" on storage.objects for select to public
using (bucket_id = 'profile-media');
drop policy if exists "profile_media_insert_own_folder" on storage.objects;
create policy "profile_media_insert_own_folder" on storage.objects for insert to authenticated
with check (bucket_id = 'profile-media' and (storage.foldername(name))[1] = (select auth.uid())::text);
drop policy if exists "profile_media_update_own_folder" on storage.objects;
create policy "profile_media_update_own_folder" on storage.objects for update to authenticated
using (bucket_id = 'profile-media' and (storage.foldername(name))[1] = (select auth.uid())::text)
with check (bucket_id = 'profile-media' and (storage.foldername(name))[1] = (select auth.uid())::text);
drop policy if exists "profile_media_delete_own_folder" on storage.objects;
create policy "profile_media_delete_own_folder" on storage.objects for delete to authenticated
using (bucket_id = 'profile-media' and (storage.foldername(name))[1] = (select auth.uid())::text);

-- Grant only the table operations needed by the app; RLS determines row access.
grant select, insert, update, delete on public.user_follows to authenticated;
grant select, insert, delete on public.user_blocks to authenticated;
grant select, insert, delete on public.user_restrictions to authenticated;
grant select, insert on public.verification_requests to authenticated;
