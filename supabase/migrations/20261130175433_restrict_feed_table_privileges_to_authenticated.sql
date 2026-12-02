revoke all on public.posts, public.post_media, public.post_reactions, public.post_comments, public.saved_posts from public, anon;
grant select,insert,update,delete on public.posts to authenticated;
grant select,insert,delete on public.post_media to authenticated;
grant select,insert,update,delete on public.post_reactions to authenticated;
grant select,insert,update,delete on public.post_comments to authenticated;
grant select,insert,delete on public.saved_posts to authenticated;
revoke all on public.feed_post_stats from public, anon;
grant select on public.feed_post_stats to authenticated;
