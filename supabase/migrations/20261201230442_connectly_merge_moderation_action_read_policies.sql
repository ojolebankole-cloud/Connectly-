drop policy if exists moderation_actions_moderator_read on public.moderation_actions;
drop policy if exists moderation_actions_target_read on public.moderation_actions;
create policy moderation_actions_moderator_or_target_read on public.moderation_actions
for select to authenticated
using(private.is_platform_moderator() or target_user_id=(select auth.uid()));
