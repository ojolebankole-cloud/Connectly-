drop policy if exists stories_read_visible_or_owner on public.stories;
drop policy if exists story_media_read_visible on public.story_media;
drop policy if exists story_views_insert_visible on public.story_views;
drop policy if exists story_reactions_read_visible_or_owner on public.story_reactions;
drop policy if exists story_reactions_insert_visible on public.story_reactions;
drop policy if exists story_reactions_update_own on public.story_reactions;
drop policy if exists story_replies_read_visible_or_owner on public.story_replies;
drop policy if exists story_replies_insert_allowed on public.story_replies;
drop policy if exists stories_media_read_visible on storage.objects;

drop function if exists private.can_reply_to_story(uuid,uuid,text,timestamptz,text);
drop function if exists private.can_view_story(uuid,uuid,text,timestamptz);

create or replace function private.can_view_story(target_story_id uuid, target_author_id uuid, target_visibility text, target_expires_at timestamptz, target_archive_enabled boolean)
returns boolean language sql stable security definer set search_path = '' as $$
  select (select auth.uid()) is not null and (
    (target_author_id = (select auth.uid()) and (target_expires_at > now() or target_archive_enabled))
    or (
      target_expires_at > now()
      and not exists (
        select 1 from public.user_blocks b
        where (b.blocker_id = target_author_id and b.blocked_id = (select auth.uid()))
           or (b.blocker_id = (select auth.uid()) and b.blocked_id = target_author_id)
      )
      and (
        (target_visibility = 'public' and not exists(select 1 from public.profiles p where p.id = target_author_id and p.is_private))
        or exists(select 1 from public.user_follows f where f.follower_id = (select auth.uid()) and f.followed_id = target_author_id and f.status = 'accepted')
      )
    )
  );
$$;
revoke all on function private.can_view_story(uuid,uuid,text,timestamptz,boolean) from public, anon;
grant execute on function private.can_view_story(uuid,uuid,text,timestamptz,boolean) to authenticated;

create or replace function private.can_reply_to_story(target_story_id uuid, target_author_id uuid, target_visibility text, target_expires_at timestamptz, target_reply_mode text, target_archive_enabled boolean)
returns boolean language sql stable security definer set search_path = '' as $$
  select private.can_view_story(target_story_id,target_author_id,target_visibility,target_expires_at,target_archive_enabled)
    and target_author_id <> (select auth.uid())
    and target_reply_mode <> 'none'
    and (target_reply_mode = 'everyone' or exists(
      select 1 from public.user_follows f where f.follower_id = (select auth.uid()) and f.followed_id = target_author_id and f.status = 'accepted'
    ));
$$;
revoke all on function private.can_reply_to_story(uuid,uuid,text,timestamptz,text,boolean) from public, anon;
grant execute on function private.can_reply_to_story(uuid,uuid,text,timestamptz,text,boolean) to authenticated;

create policy stories_read_visible_or_owner on public.stories for select to authenticated
using (private.can_view_story(id,author_id,visibility,expires_at,archive_enabled));
create policy story_media_read_visible on public.story_media for select to authenticated
using (exists(select 1 from public.stories s where s.id = story_id and private.can_view_story(s.id,s.author_id,s.visibility,s.expires_at,s.archive_enabled)));
create policy story_views_insert_visible on public.story_views for insert to authenticated
with check (viewer_id = (select auth.uid()) and exists(select 1 from public.stories s where s.id = story_id and s.author_id <> (select auth.uid()) and private.can_view_story(s.id,s.author_id,s.visibility,s.expires_at,s.archive_enabled)));
create policy story_reactions_read_visible_or_owner on public.story_reactions for select to authenticated
using (exists(select 1 from public.stories s where s.id = story_id and private.can_view_story(s.id,s.author_id,s.visibility,s.expires_at,s.archive_enabled)));
create policy story_reactions_insert_visible on public.story_reactions for insert to authenticated
with check (user_id = (select auth.uid()) and exists(select 1 from public.stories s where s.id = story_id and private.can_view_story(s.id,s.author_id,s.visibility,s.expires_at,s.archive_enabled)));
create policy story_reactions_update_own on public.story_reactions for update to authenticated
using (user_id = (select auth.uid())) with check (user_id = (select auth.uid()) and exists(select 1 from public.stories s where s.id = story_id and private.can_view_story(s.id,s.author_id,s.visibility,s.expires_at,s.archive_enabled)));
create policy story_replies_read_visible_or_owner on public.story_replies for select to authenticated
using (exists(select 1 from public.stories s where s.id = story_id and private.can_view_story(s.id,s.author_id,s.visibility,s.expires_at,s.archive_enabled)));
create policy story_replies_insert_allowed on public.story_replies for insert to authenticated
with check (author_id = (select auth.uid()) and exists(select 1 from public.stories s where s.id = story_id and private.can_reply_to_story(s.id,s.author_id,s.visibility,s.expires_at,s.reply_mode,s.archive_enabled)));
create policy stories_media_read_visible on storage.objects for select to authenticated
using (bucket_id = 'stories-media' and exists(
  select 1 from public.stories s where s.id::text = (storage.foldername(name))[2]
    and private.can_view_story(s.id,s.author_id,s.visibility,s.expires_at,s.archive_enabled)
));
