create or replace function private.label_connectly_story_reply_notification()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  update public.connectly_message_notification_outbox
  set body = 'Replied to your story',
      payload = coalesce(payload, '{}'::jsonb) || jsonb_build_object(
        'story_reply', true,
        'story_context', left(coalesce(new.story_context, ''), 300)
      )
  where message_id = new.id and sender_id = new.sender_id;
  return new;
end;
$$;
revoke all on function private.label_connectly_story_reply_notification() from public, anon, authenticated;
drop trigger if exists connectly_story_reply_notification on public.messages;
create trigger connectly_story_reply_notification
after insert on public.messages
for each row when (new.deleted_at is null and new.story_reply = true)
execute function private.label_connectly_story_reply_notification();
