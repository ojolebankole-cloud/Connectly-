create or replace function public.connectly_claim_platform_owner(p_bootstrap_token text)
returns void language plpgsql security definer set search_path=''
as $$ declare v_user uuid:=(select auth.uid()); v_hash bytea; begin
 if v_user is null then raise exception 'Sign in before claiming platform ownership.' using errcode='28000'; end if;
 if exists(select 1 from private.platform_moderators where active) then raise exception 'Platform owner has already been provisioned.' using errcode='42501'; end if;
 select token_hash into v_hash from private.moderator_bootstrap where singleton and expires_at>now() for update;
 if v_hash is null or extensions.digest(convert_to(coalesce(p_bootstrap_token,''),'UTF8'),'sha256')<>v_hash then raise exception 'Bootstrap token is invalid or expired.' using errcode='42501'; end if;
 insert into private.platform_moderators(user_id,role,active,granted_by) values(v_user,'owner',true,null);
 delete from private.moderator_bootstrap where singleton;
end; $$;
revoke all on function public.connectly_claim_platform_owner(text) from public,anon;
grant execute on function public.connectly_claim_platform_owner(text) to authenticated;

create or replace function private.set_moderation_action_target()
returns trigger language plpgsql security definer set search_path=''
as $$ begin
 if new.target_user_id is null then
  new.target_user_id := case
   when new.report_type='user' then (select reported_user_id from public.user_reports where id=new.report_id)
   when new.report_type='content' then (select reported_user_id from public.content_reports where id=new.report_id)
   when new.report_type='moment' then (select m.creator_id from public.moment_reports r join public.moments m on m.id=r.moment_id where r.id=new.report_id)
   when new.report_type='community' then (select reported_user_id from public.community_reports where id=new.report_id)
   else null end;
 end if;
 return new;
end; $$;
revoke all on function private.set_moderation_action_target() from public,anon,authenticated;

drop policy if exists "media scope members read metadata" on public.media_assets;
create policy "media scope members read metadata" on public.media_assets for select to authenticated using(
 ((scope_type='conversation') and exists(select 1 from public.conversation_members m where m.conversation_id=scope_id and m.user_id=(select auth.uid())) and not private.is_blocked_between(owner_id))
 or ((scope_type='group') and private.is_chat_group_member(scope_id) and not private.is_blocked_between(owner_id))
 or ((scope_type='community') and private.is_community_member(scope_id) and not private.is_blocked_between(owner_id))
);
create or replace function public.connectly_is_account_restricted_admin(p_user_id uuid)
returns boolean language sql stable security definer set search_path=''
as $$ select private.is_account_restricted(p_user_id); $$;
revoke all on function public.connectly_is_account_restricted_admin(uuid) from public,anon,authenticated;
grant execute on function public.connectly_is_account_restricted_admin(uuid) to service_role;

create or replace function public.connectly_purge_moderation_retention()
returns jsonb language plpgsql security definer set search_path=''
as $$
declare v_content integer:=0; v_user integer:=0; v_community integer:=0; v_moment integer:=0; v_appeals integer:=0; v_audit integer:=0; v_evidence integer:=0;
begin
 if coalesce((select auth.jwt()->>'role'),'')<>'service_role' and current_user<>'postgres' then raise exception 'Privileged scheduler required' using errcode='42501'; end if;
 update public.content_reports set evidence_text='',details='' where status in ('actioned','dismissed') and updated_at<now()-interval '180 days' and (evidence_text<>'' or details<>''); get diagnostics v_evidence=row_count;
 update public.user_reports set details='' where status in ('actioned','dismissed') and updated_at<now()-interval '180 days' and details<>'';
 update public.community_reports set details='' where status in ('actioned','dismissed','reviewed') and created_at<now()-interval '180 days' and details<>'';
 update public.moment_reports set details='' where status in ('actioned','dismissed','reviewed') and created_at<now()-interval '180 days' and details<>'';
 delete from public.content_reports where status in ('actioned','dismissed') and updated_at<now()-interval '2 years'; get diagnostics v_content=row_count;
 delete from public.user_reports where status in ('actioned','dismissed') and updated_at<now()-interval '2 years'; get diagnostics v_user=row_count;
 delete from public.community_reports where status in ('actioned','dismissed','reviewed') and created_at<now()-interval '2 years'; get diagnostics v_community=row_count;
 delete from public.moment_reports where status in ('actioned','dismissed','reviewed') and created_at<now()-interval '2 years'; get diagnostics v_moment=row_count;
 delete from public.moderation_appeals where status='resolved' and reviewed_at<now()-interval '3 years'; get diagnostics v_appeals=row_count;
 delete from public.moderation_actions where created_at<now()-interval '7 years' and not exists(select 1 from public.moderation_appeals a where a.moderation_action_id=moderation_actions.id); get diagnostics v_audit=row_count;
 return jsonb_build_object('content_reports_deleted',v_content,'user_reports_deleted',v_user,'community_reports_deleted',v_community,'moment_reports_deleted',v_moment,'appeals_deleted',v_appeals,'moderation_audit_rows_deleted',v_audit,'evidence_rows_redacted',v_evidence);
end; $$;
