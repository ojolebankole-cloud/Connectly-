alter table public.chat_group_messages drop constraint if exists chat_group_messages_message_type_check;
alter table public.chat_group_messages add constraint chat_group_messages_message_type_check
check(message_type in ('text','image','video','audio','voice_note','document','file'));
