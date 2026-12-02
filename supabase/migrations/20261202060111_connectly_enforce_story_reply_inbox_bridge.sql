-- Force every Story reply through the atomic RPC so no reply is persisted
-- without its matching inbox message and notification event.
revoke insert on public.story_replies from authenticated;

create or replace function private.validate_story_reply_message()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if new.story_reply then
    if not exists (
      select 1 from public.story_replies r
      where r.author_id = new.sender_id
        and r.conversation_id = new.conversation_id
        and r.body = new.body
        and r.message_id is null
    ) then
      raise exception 'Story replies must be created through the Story reply workflow.' using errcode = '42501';
    end if;
  end if;
  return new;
end;
$$;
revoke all on function private.validate_story_reply_message() from public,anon,authenticated;
drop trigger if exists connectly_validate_story_reply_message on public.messages;
create trigger connectly_validate_story_reply_message
before insert on public.messages
for each row when (new.story_reply = true)
execute function private.validate_story_reply_message();
