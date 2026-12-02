revoke all on public.stories, public.story_media, public.story_views, public.story_reactions, public.story_replies from public, anon, authenticated;
grant select, insert, delete on public.stories to authenticated;
grant select, insert, delete on public.story_media to authenticated;
grant select, insert on public.story_views to authenticated;
grant select, insert, update, delete on public.story_reactions to authenticated;
grant select, insert on public.story_replies to authenticated;
