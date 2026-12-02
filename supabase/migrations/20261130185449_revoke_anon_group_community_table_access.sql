revoke all on table public.chat_groups,public.chat_group_members,public.chat_group_messages,public.chat_group_message_reactions,public.communities,public.community_members,public.community_channels,public.community_messages,public.community_reports,public.community_moderation_actions from anon, public;
grant select,insert,update,delete on table public.chat_groups,public.chat_group_members,public.chat_group_messages,public.chat_group_message_reactions,public.communities,public.community_members,public.community_channels,public.community_messages to authenticated;
grant select,insert on table public.community_reports to authenticated;
grant update(status) on table public.community_reports to authenticated;
grant select,insert on table public.community_moderation_actions to authenticated;
