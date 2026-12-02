create or replace function private.claim_e2ee_bundle(p_user_id uuid,p_device_id integer)
returns jsonb language plpgsql security definer set search_path=''
as $$
declare v_me uuid := (select auth.uid()); v_row public.e2ee_devices%rowtype; v_prekey jsonb;
begin
 if v_me is null then raise exception 'Authentication required' using errcode='28000'; end if;
 if p_user_id is null or p_device_id is null or p_user_id=v_me then raise exception 'Invalid key bundle target' using errcode='22023'; end if;
 if private.is_blocked_between(p_user_id) then raise exception 'Key bundle unavailable' using errcode='42501'; end if;
 if exists(select 1 from public.profiles p where p.id=p_user_id and p.is_private)
  and not exists(select 1 from public.user_follows f where f.follower_id=v_me and f.followed_id=p_user_id and f.status='accepted') then
  raise exception 'Key bundle unavailable' using errcode='42501';
 end if;
 perform private.consume_rate_limit(v_me,'e2ee_bundle',30,3600);
 select * into v_row from public.e2ee_devices where user_id=p_user_id and device_id=p_device_id and is_active for update;
 if not found then raise exception 'Key bundle unavailable' using errcode='P0002'; end if;
 select e.value into v_prekey from jsonb_array_elements(v_row.one_time_prekeys) e(value) limit 1;
 if v_prekey is not null then
  update public.e2ee_devices set one_time_prekeys=coalesce((select jsonb_agg(e.value) from jsonb_array_elements(v_row.one_time_prekeys) with ordinality e(value,ord) where e.ord>1),'[]'::jsonb),updated_at=now()
  where user_id=p_user_id and device_id=p_device_id;
 end if;
 return jsonb_build_object('user_id',v_row.user_id,'device_id',v_row.device_id,'registration_id',v_row.registration_id,
  'identity_key',v_row.identity_key,'signed_pre_key_id',v_row.signed_pre_key_id,'signed_pre_key_public',v_row.signed_pre_key_public,
  'signed_pre_key_signature',v_row.signed_pre_key_signature,'kyber_pre_key_id',v_row.kyber_pre_key_id,
  'kyber_pre_key_public',v_row.kyber_pre_key_public,'kyber_pre_key_signature',v_row.kyber_pre_key_signature,'one_time_prekey',v_prekey);
end; $$;
revoke all on function private.claim_e2ee_bundle(uuid,integer) from public,anon;
grant execute on function private.claim_e2ee_bundle(uuid,integer) to authenticated;
create or replace function public.connectly_claim_e2ee_bundle(p_user_id uuid,p_device_id integer)
returns jsonb language sql security invoker set search_path=''
as $$ select private.claim_e2ee_bundle(p_user_id,p_device_id); $$;
revoke all on function public.connectly_claim_e2ee_bundle(uuid,integer) from public,anon;
grant execute on function public.connectly_claim_e2ee_bundle(uuid,integer) to authenticated;

create or replace function private.moderate_report(p_report_type text,p_report_id uuid,p_action text,p_reason text default '',p_suspend_hours integer default 24)
returns void language plpgsql security definer set search_path=''
as $$
declare v_moderator uuid := (select auth.uid()); v_target uuid; v_content_type text; v_content_id uuid; v_message_id uuid;
begin
 if v_moderator is null or not private.is_platform_moderator() then raise exception 'Moderator access required' using errcode='42501'; end if;
 if p_action not in ('reviewed','warned','content_removed','user_suspended','user_banned','user_restored','dismissed','referred') then raise exception 'Unsupported moderation action' using errcode='22023'; end if;
 if p_suspend_hours<1 or p_suspend_hours>720 then raise exception 'Suspension duration must be 1–720 hours' using errcode='22023'; end if;
 if p_report_type='user' then
  select reported_user_id into v_target from public.user_reports where id=p_report_id;
  if v_target is null then raise exception 'Report not found' using errcode='P0002'; end if;
  update public.user_reports set status=case when p_action='dismissed' then 'dismissed' when p_action in ('content_removed','user_suspended','user_banned','user_restored') then 'actioned' else 'in_review' end,updated_at=now() where id=p_report_id;
 elsif p_report_type='content' then
  select reported_user_id,content_type,content_id into v_target,v_content_type,v_content_id from public.content_reports where id=p_report_id;
  if v_content_type is null then raise exception 'Report not found' using errcode='P0002'; end if;
  update public.content_reports set status=case when p_action='dismissed' then 'dismissed' when p_action in ('content_removed','user_banned','user_suspended','user_restored') then 'actioned' else 'in_review' end,updated_at=now() where id=p_report_id;
  if p_action='content_removed' then
   if v_content_type='post' then update public.posts set moderation_status='removed' where id=v_content_id;
   elsif v_content_type='moment' then update public.moments set moderation_status='removed' where id=v_content_id;
   elsif v_content_type='story' then update public.stories set moderation_status='removed' where id=v_content_id;
   elsif v_content_type='group_message' then update public.chat_group_messages set deleted_at=now() where id=v_content_id;
   elsif v_content_type='community_message' then update public.community_messages set deleted_at=now() where id=v_content_id; end if;
  end if;
 elsif p_report_type='moment' then
  select m.creator_id,m.id into v_target,v_content_id from public.moment_reports r join public.moments m on m.id=r.moment_id where r.id=p_report_id;
  if v_content_id is null then raise exception 'Report not found' using errcode='P0002'; end if;
  update public.moment_reports set status=case when p_action='dismissed' then 'dismissed' when p_action='content_removed' then 'actioned' else 'reviewed' end where id=p_report_id;
  if p_action='content_removed' then update public.moments set moderation_status='removed' where id=v_content_id; end if;
 elsif p_report_type='community' then
  select reported_user_id,message_id into v_target,v_message_id from public.community_reports where id=p_report_id;
  if not found then raise exception 'Report not found' using errcode='P0002'; end if;
  update public.community_reports set status=case when p_action='dismissed' then 'dismissed' when p_action='content_removed' then 'actioned' else 'reviewed' end where id=p_report_id;
  if p_action='content_removed' and v_message_id is not null then update public.community_messages set deleted_at=now() where id=v_message_id; end if;
 else raise exception 'Unsupported report type' using errcode='22023'; end if;
 if p_action in ('user_suspended','user_banned') then
  if v_target is null then raise exception 'This report has no target user' using errcode='22023'; end if;
  insert into private.account_restrictions(user_id,restriction_type,reason,starts_at,expires_at,created_by)
  values(v_target,case when p_action='user_banned' then 'banned' else 'suspended' end,left(coalesce(p_reason,''),1000),now(),case when p_action='user_banned' then null else now()+make_interval(hours=>p_suspend_hours) end,v_moderator)
  on conflict(user_id) do update set restriction_type=excluded.restriction_type,reason=excluded.reason,starts_at=now(),expires_at=excluded.expires_at,created_by=v_moderator;
 elsif p_action='user_restored' then
  if v_target is null then raise exception 'This report has no target user' using errcode='22023'; end if;
  delete from private.account_restrictions where user_id=v_target;
 end if;
 insert into public.moderation_actions(moderator_id,report_type,report_id,action,reason)
 values(v_moderator,p_report_type,p_report_id,p_action,left(coalesce(p_reason,''),2000));
end; $$;
revoke all on function private.moderate_report(text,uuid,text,text,integer) from public,anon;
grant execute on function private.moderate_report(text,uuid,text,text,integer) to authenticated;
create or replace function public.connectly_moderate_report(p_report_type text,p_report_id uuid,p_action text,p_reason text default '',p_suspend_hours integer default 24)
returns void language sql security invoker set search_path=''
as $$ select private.moderate_report(p_report_type,p_report_id,p_action,p_reason,p_suspend_hours); $$;
revoke all on function public.connectly_moderate_report(text,uuid,text,text,integer) from public,anon;
grant execute on function public.connectly_moderate_report(text,uuid,text,text,integer) to authenticated;

drop policy account_data_requests_moderator_read on public.account_data_requests;
drop policy account_data_requests_own_read on public.account_data_requests;
create policy account_data_requests_read_own_or_moderator on public.account_data_requests for select to authenticated using(user_id=(select auth.uid()) or private.is_platform_moderator());

drop policy community_reports_platform_moderator_read on public.community_reports;
drop policy community_reports_platform_moderator_update on public.community_reports;
drop policy "reporters and moderators read reports" on public.community_reports;
create policy "reporters and moderators read reports" on public.community_reports for select to authenticated using(reporter_id=(select auth.uid()) or private.is_community_moderator(community_id) or private.is_platform_moderator());
drop policy "moderators update reports" on public.community_reports;
create policy "moderators update reports" on public.community_reports for update to authenticated using(private.is_community_moderator(community_id) or private.is_platform_moderator()) with check(private.is_community_moderator(community_id) or private.is_platform_moderator());

drop policy moment_reports_platform_moderator_read on public.moment_reports;
drop policy moment_reports_own_read on public.moment_reports;
create policy moment_reports_own_or_platform_moderator_read on public.moment_reports for select to authenticated using(reporter_id=(select auth.uid()) or private.is_platform_moderator());

drop policy posts_platform_moderator_update on public.posts;
drop policy posts_update_own on public.posts;
create policy posts_update_own_or_moderator on public.posts for update to authenticated using(author_id=(select auth.uid()) or private.is_platform_moderator()) with check(author_id=(select auth.uid()) or private.is_platform_moderator());
