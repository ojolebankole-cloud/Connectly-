create policy "call participants join private call topics"
on realtime.messages
for select to authenticated
using (
  (
    split_part(realtime.topic(),':',1) in ('call-signals','call-members','call-state')
    and private.is_call_participant(split_part(realtime.topic(),':',2)::uuid)
  )
  or (
    split_part(realtime.topic(),':',1) in ('incoming-call-alerts','my-calls')
    and split_part(realtime.topic(),':',2)::uuid=(select auth.uid())
  )
);
