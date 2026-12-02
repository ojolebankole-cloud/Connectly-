drop policy if exists feed_media_public_read on storage.objects;
drop policy if exists feed_media_read_visible on storage.objects;
create policy feed_media_read_visible on storage.objects for select to authenticated
using (
 bucket_id='feed-media'
 and exists (
   select 1 from public.posts p
   where p.id::text=(storage.foldername(name))[2]
     and private.can_view_post(p.author_id,p.visibility)
 )
);
update storage.buckets set public=false where id='feed-media';

create or replace function public.guard_post_identity_fields()
returns trigger language plpgsql set search_path = '' as $$
begin
 if new.author_id is distinct from old.author_id
    or new.shared_post_id is distinct from old.shared_post_id
    or new.created_at is distinct from old.created_at then
  raise exception 'Post identity and original-share fields are immutable.' using errcode='42501';
 end if;
 return new;
end;
$$;
revoke all on function public.guard_post_identity_fields() from public, anon, authenticated;
create trigger guard_post_identity_fields before update on public.posts
for each row execute function public.guard_post_identity_fields();

create or replace function public.guard_comment_identity_fields()
returns trigger language plpgsql set search_path = '' as $$
begin
 if new.post_id is distinct from old.post_id
    or new.author_id is distinct from old.author_id
    or new.parent_comment_id is distinct from old.parent_comment_id
    or new.created_at is distinct from old.created_at then
  raise exception 'Comment identity fields are immutable.' using errcode='42501';
 end if;
 return new;
end;
$$;
revoke all on function public.guard_comment_identity_fields() from public, anon, authenticated;
create trigger guard_comment_identity_fields before update on public.post_comments
for each row execute function public.guard_comment_identity_fields();

drop policy if exists post_reactions_update_own on public.post_reactions;
create policy post_reactions_update_own on public.post_reactions for update to authenticated
using(user_id=(select auth.uid()))
with check(user_id=(select auth.uid()) and exists(select 1 from public.posts p where p.id=post_id and private.can_interact_with_post(p.author_id)));
