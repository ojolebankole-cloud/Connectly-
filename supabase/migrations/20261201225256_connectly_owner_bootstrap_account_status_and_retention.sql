create table if not exists private.moderator_bootstrap(singleton boolean primary key default true check(singleton),token_hash bytea not null,expires_at timestamptz not null);
alter table private.moderator_bootstrap enable row level security;
revoke all on private.moderator_bootstrap from public,anon,authenticated;
insert into private.moderator_bootstrap(singleton,token_hash,expires_at)
values(true,decode('e034932a5fcbcee97a6e43b2f0b235e298008b263a5d0eeeacd6656ce8f8ff43','hex'),now()+interval '30 days') on conflict(singleton) do nothing;

create function public.connectly_claim_platform_owner(p_bootstrap_token text)
returns void language plpgsql security definer set search_path=''
as $$ declare v_user uuid:=(select auth.uid()); v_hash bytea; begin
 if v_user is null then raise exception 'Sign in before claiming platform ownership.' using errcode='28000'; end if;
 if exists(select 1 from private.platform_moderators where active) then raise exception 'Platform owner has already been provisioned.' using errcode='42501'; end if;
 select token_hash into v_hash from private.moderator_bootstrap where singleton and expires_at>now() for update;
 if v_hash is null or extensions.digest(convert_to(coalesce(p_bootstrap_token,''),'UTF8'),'sha256')<>v_hash then raise exception 'Bootstrap token is invalid or expired.' using errcode='42501'; end if;
 insert into private.platform_moderators(user_id,granted_by) values(v_user,null);
 delete from private.moderator_bootstrap where singleton;
end; $$;
revoke all on function public.connectly_claim_platform_owner(text) from public,anon;
grant execute on function public.connectly_claim_platform_owner(text) to authenticated;

create function public.connectly_get_account_restriction()
returns jsonb language sql stable security definer set search_path=''
as $$ select coalesce((select jsonb_build_object('restricted',true,'type',r.restriction_type,'reason',r.reason,'starts_at',r.starts_at,'expires_at',r.expires_at) from private.account_restrictions r where r.user_id=(select auth.uid()) and r.starts_at<=now() and (r.restriction_type='banned' or r.expires_at>now()) limit 1),jsonb_build_object('restricted',false)); $$;
revoke all on function public.connectly_get_account_restriction() from public,anon;
grant execute on function public.connectly_get_account_restriction() to authenticated;
create function public.connectly_my_moderation_actions()
returns table(id uuid,action text,reason text,report_type text,created_at timestamptz,appeal_status text)
language sql stable security definer set search_path=''
as $$ select a.id,a.action,a.reason,a.report_type,a.created_at,ap.status from public.moderation_actions a left join public.moderation_appeals ap on ap.moderation_action_id=a.id where a.target_user_id=(select auth.uid()) and a.action in ('warned','content_removed','user_suspended','user_banned') order by a.created_at desc limit 100; $$;
revoke all on function public.connectly_my_moderation_actions() from public,anon;
grant execute on function public.connectly_my_moderation_actions() to authenticated;
create or replace function public.connectly_is_platform_moderator()
returns boolean language sql stable set search_path=''
as $$ select private.is_platform_moderator(); $$;
revoke all on function public.connectly_is_platform_moderator() from public,anon;
grant execute on function public.connectly_is_platform_moderator() to authenticated;

create function public.connectly_provision_moderator_by_username(p_username text,p_role text default 'moderator')
returns void language plpgsql security definer set search_path=''
as $$ declare v_id uuid; begin
 if not private.is_platform_admin() then raise exception 'Platform owner or lead moderator access required' using errcode='42501'; end if;
 if p_role not in ('lead_moderator','moderator','appeals_reviewer') then raise exception 'Invalid moderator role' using errcode='22023'; end if;
 select id into v_id from public.profiles where username=lower(trim(both '@' from p_username));
 if v_id is null then raise exception 'No Connectly account matches that username.' using errcode='P0002'; end if;
 if v_id=(select auth.uid()) then raise exception 'You cannot change your own moderator role here.' using errcode='22023'; end if;
 insert into private.platform_moderators(user_id,role,active,granted_by) values(v_id,p_role,true,(select auth.uid()))
 on conflict(user_id) do update set role=excluded.role,active=true,granted_by=excluded.granted_by,granted_at=now();
end; $$;
revoke all on function public.connectly_provision_moderator_by_username(text,text) from public,anon;
grant execute on function public.connectly_provision_moderator_by_username(text,text) to authenticated;

create function public.connectly_purge_moderation_retention()
returns jsonb language plpgsql security definer set search_path=''
as $$ declare v_reports integer:=0; v_appeals integer:=0; v_evidence integer:=0; begin
 if coalesce((select auth.jwt()->>'role'),'')<>'service_role' and current_user<>'postgres' then raise exception 'Privileged scheduler required' using errcode='42501'; end if;
 update public.content_reports set evidence_text='',details='' where status in ('actioned','dismissed') and updated_at<now()-interval '180 days' and (evidence_text<>'' or details<>''); get diagnostics v_evidence=row_count;
 update public.user_reports set details='' where status in ('actioned','dismissed') and updated_at<now()-interval '180 days' and details<>'';
 delete from public.content_reports where status in ('actioned','dismissed') and updated_at<now()-interval '2 years'; get diagnostics v_reports=row_count;
 delete from public.moderation_appeals where status='resolved' and reviewed_at<now()-interval '3 years'; get diagnostics v_appeals=row_count;
 delete from public.user_reports where status in ('actioned','dismissed') and updated_at<now()-interval '2 years';
 return jsonb_build_object('content_reports_deleted',v_reports,'appeals_deleted',v_appeals,'evidence_rows_redacted',v_evidence);
end; $$;
revoke all on function public.connectly_purge_moderation_retention() from public,anon,authenticated;
grant execute on function public.connectly_purge_moderation_retention() to service_role;
select cron.unschedule(jobid) from cron.job where jobname='connectly-moderation-retention-daily';
select cron.schedule('connectly-moderation-retention-daily','30 3 * * *','select public.connectly_purge_moderation_retention();');
