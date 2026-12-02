alter table public.posts drop constraint if exists posts_shared_post_id_fkey;
alter table public.posts add constraint posts_shared_post_id_fkey
 foreign key(shared_post_id) references public.posts(id) on delete cascade;
create or replace function public.set_feed_row_updated_at()
returns trigger language plpgsql set search_path = '' as $$
begin new.updated_at = now(); return new; end;
$$;
revoke all on function public.set_feed_row_updated_at() from public, anon, authenticated;
create trigger set_posts_updated_at before update on public.posts
for each row execute function public.set_feed_row_updated_at();
create trigger set_post_reactions_updated_at before update on public.post_reactions
for each row execute function public.set_feed_row_updated_at();
create trigger set_post_comments_updated_at before update on public.post_comments
for each row execute function public.set_feed_row_updated_at();

create or replace function private.can_interact_with_post(target_author_id uuid)
returns boolean language sql stable security definer set search_path = '' as $$
 select private.can_view_post(target_author_id,'public')
 and not exists(select 1 from public.user_restrictions r
   where r.restrictor_id=target_author_id and r.restricted_id=(select auth.uid()));
$$;
revoke all on function private.can_interact_with_post(uuid) from public, anon;
grant execute on function private.can_interact_with_post(uuid) to authenticated;

drop policy if exists post_reactions_insert_own on public.post_reactions;
create policy post_reactions_insert_own on public.post_reactions for insert to authenticated
with check(user_id=(select auth.uid()) and exists(select 1 from public.posts p where p.id=post_id and private.can_interact_with_post(p.author_id)));
drop policy if exists post_comments_insert_own on public.post_comments;
create policy post_comments_insert_own on public.post_comments for insert to authenticated
with check(author_id=(select auth.uid()) and exists(select 1 from public.posts p where p.id=post_id and private.can_interact_with_post(p.author_id))
 and (parent_comment_id is null or exists(select 1 from public.post_comments c where c.id=parent_comment_id and c.post_id=post_id)));
