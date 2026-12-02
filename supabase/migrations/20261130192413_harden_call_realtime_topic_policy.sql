drop policy if exists "call participants join private call topics" on realtime.messages;
create policy "call participants join private call topics"
on realtime.messages
for select to authenticated
using (
  case
    when split_part(realtime.topic(),':',1) in ('call-signals','call-members','call-state') then
      case when split_part(realtime.topic(),':',2) ~* '^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$'
        then private.is_call_participant(split_part(realtime.topic(),':',2)::uuid) else false end
    when split_part(realtime.topic(),':',1) in ('incoming-call-alerts','my-calls') then
      case when split_part(realtime.topic(),':',2) ~* '^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$'
        then split_part(realtime.topic(),':',2)::uuid=(select auth.uid()) else false end
    else false
  end
);
