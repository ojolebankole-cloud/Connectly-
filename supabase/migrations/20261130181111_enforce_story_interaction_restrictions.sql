drop policy if exists story_reactions_insert_visible on public.story_reactions;
drop policy if exists story_reactions_update_own on public.story_reactions;
drop policy if exists story_replies_insert_allowed on public.story_replies;
drop function if exists private.can_reply_to_story(uuid,uuid,text,timestamptz,text,boolean);

create or replace function private.can_interact_with_story(target_story_id uuid, target_author_id uuid, target_visibility text, target_expires_at timestamptz, target_archive_enabled boolean)
returns boolean language sql stable security definer set search_path = '' as $$
  select private.can_view_story(target_story_id,target_author_id,target_visibility,target_expires_at,target_archive_enabled)
    and not exists (
      select 1 from public.user_restrictions r
      where r.restrictor_id = target_author_id and r.restricted_id = (select auth.uid())
    );
$$;
revoke all on function private.can_interact_with_story(uuid,uuid,text,timestamptz,boolean) from public, anon;
grant execute on function private.can_interact_with_story(uuid,uuid,text,timestamptz,boolean) to authenticated;

create or replace function private.can_reply_to_story(target_story_id uuid, target_author_id uuid, target_visibility text, target_expires_at timestamptz, target_reply_mode text, target_archive_enabled boolean)
returns boolean language sql stable security definer set search_path = '' as $$
  select private.can_interact_with_story(target_story_id,target_author_id,target_visibility,target_expires_at,target_archive_enabled)
    and target_author_id <> (select auth.uid())
    and target_reply_mode <> 'none'
    and (target_reply_mode = 'everyone' or exists(
      select 1 from public.user_follows f where f.follower_id = (select auth.uid()) and f.followed_id = target_author_id and f.status = 'accepted'
    ));
$$;
revoke all on function private.can_reply_to_story(uuid,uuid,text,timestamptz,text,boolean) from public, anon;
grant execute on function private.can_reply_to_story(uuid,uuid,text,timestamptz,text,boolean) to authenticated;

create policy story_reactions_insert_visible on public.story_reactions for insert to authenticated
with check (user_id = (select auth.uid()) and exists(select 1 from public.stories s where s.id = story_id and private.can_interact_with_story(s.id,s.author_id,s.visibility,s.expires_at,s.archive_enabled)));
create policy story_reactions_update_own on public.story_reactions for update to authenticated
using (user_id = (select auth.uid())) with check (user_id = (select auth.uid()) and exists(select 1 from public.stories s where s.id = story_id and private.can_interact_with_story(s.id,s.author_id,s.visibility,s.expires_at,s.archive_enabled)));
create policy story_replies_insert_allowed on public.story_replies for insert to authenticated
with check (author_id = (select auth.uid()) and exists(select 1 from public.stories s where s.id = story_id and private.can_reply_to_story(s.id,s.author_id,s.visibility,s.expires_at,s.reply_mode,s.archive_enabled)));
