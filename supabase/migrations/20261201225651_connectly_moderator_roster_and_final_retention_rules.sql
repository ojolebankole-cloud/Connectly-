create function public.connectly_list_platform_moderators()
returns table(user_id uuid,username text,display_name text,role text,active boolean,granted_at timestamptz)
language plpgsql stable security definer set search_path=''
as $$ begin
 if not private.is_platform_admin() then raise exception 'Platform owner or lead moderator access required' using errcode='42501'; end if;
 return query select m.user_id,p.username,p.display_name,m.role,m.active,m.granted_at from private.platform_moderators m left join public.profiles p on p.id=m.user_id
 order by case m.role when 'owner' then 0 when 'lead_moderator' then 1 when 'moderator' then 2 else 3 end,m.granted_at;
end; $$;
revoke all on function public.connectly_list_platform_moderators() from public,anon;
grant execute on function public.connectly_list_platform_moderators() to authenticated;
create function public.connectly_revoke_moderator_by_username(p_username text)
returns void language plpgsql security definer set search_path=''
as $$ declare v_id uuid; begin
 if not private.is_platform_admin() then raise exception 'Platform owner or lead moderator access required' using errcode='42501'; end if;
 select id into v_id from public.profiles where username=lower(trim(both '@' from p_username));
 if v_id is null then raise exception 'No Connectly account matches that username.' using errcode='P0002'; end if;
 if exists(select 1 from private.platform_moderators where user_id=v_id and role='owner' and active) then raise exception 'The platform owner cannot be revoked.' using errcode='42501'; end if;
 update private.platform_moderators set active=false where user_id=v_id;
end; $$;
revoke all on function public.connectly_revoke_moderator_by_username(text) from public,anon;
grant execute on function public.connectly_revoke_moderator_by_username(text) to authenticated;
create or replace function public.connectly_purge_moderation_retention()
returns jsonb language plpgsql security definer set search_path=''
as $$ declare v_content integer:=0; v_user integer:=0; v_community integer:=0; v_moment integer:=0; v_appeals integer:=0; v_audit integer:=0; v_community_audit integer:=0; v_evidence integer:=0; begin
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
 delete from public.community_moderation_actions where created_at<now()-interval '7 years'; get diagnostics v_community_audit=row_count;
 return jsonb_build_object('content_reports_deleted',v_content,'user_reports_deleted',v_user,'community_reports_deleted',v_community,'moment_reports_deleted',v_moment,'appeals_deleted',v_appeals,'moderation_audit_rows_deleted',v_audit,'community_audit_rows_deleted',v_community_audit,'evidence_rows_redacted',v_evidence);
end; $$;
