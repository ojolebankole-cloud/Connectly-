alter table public.connectly_message_notification_outbox
 add column if not exists claimed_at timestamptz;
create index if not exists connectly_message_notification_stale_claim_idx
 on public.connectly_message_notification_outbox(claimed_at)
 where status='processing';

create or replace function public.connectly_claim_message_notification_batch(p_limit integer default 100)
returns setof public.connectly_message_notification_outbox
language plpgsql security definer set search_path=''
as $$
begin
 if coalesce((select auth.jwt()->>'role'),'')<>'service_role' then raise exception 'Service role required' using errcode='42501'; end if;
 update public.connectly_message_notification_outbox
 set status='dead',last_error='Worker claim expired after the final retry.',claimed_at=null
 where status='processing' and claimed_at<now()-interval '5 minutes' and attempts>=8;
 return query
 with candidates as (
  select id from public.connectly_message_notification_outbox
  where attempts<8 and (
    (status='pending' and next_attempt_at<=now())
    or (status='processing' and claimed_at<now()-interval '5 minutes')
  )
  order by created_at for update skip locked limit greatest(1,least(p_limit,200))
 )
 update public.connectly_message_notification_outbox o
 set status='processing',attempts=attempts+1,claimed_at=now()
 from candidates c where o.id=c.id
 returning o.*;
end; $$;
revoke all on function public.connectly_claim_message_notification_batch(integer) from public,anon,authenticated;
grant execute on function public.connectly_claim_message_notification_batch(integer) to service_role;

create or replace function public.connectly_finish_message_notification(p_id uuid,p_success boolean,p_error text default null)
returns void language plpgsql security definer set search_path=''
as $$
begin
 if coalesce((select auth.jwt()->>'role'),'')<>'service_role' then raise exception 'Service role required' using errcode='42501'; end if;
 update public.connectly_message_notification_outbox
 set status=case when p_success then 'sent' when attempts>=8 then 'dead' else 'pending' end,
     delivered_at=case when p_success then now() else null end,
     last_error=case when p_success then null else left(coalesce(p_error,'Delivery failed'),1000) end,
     next_attempt_at=now()+make_interval(mins=>least(360,power(2,least(attempts,8))::integer)),
     claimed_at=null
 where id=p_id and status='processing';
end; $$;
revoke all on function public.connectly_finish_message_notification(uuid,boolean,text) from public,anon,authenticated;
grant execute on function public.connectly_finish_message_notification(uuid,boolean,text) to service_role;
