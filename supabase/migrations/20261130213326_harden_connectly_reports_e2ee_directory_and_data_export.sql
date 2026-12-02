create unique index user_reports_no_duplicate_open_idx on public.user_reports(reporter_id,reported_user_id,reason) where status='open';
create unique index content_reports_no_duplicate_open_idx on public.content_reports(reporter_id,content_type,content_id,reason) where status='open';

create or replace function private.validate_content_report()
returns trigger language plpgsql security definer set search_path=''
as $$ declare v_target uuid;
begin
 if new.reporter_id<>(select auth.uid()) then raise exception 'Invalid report owner' using errcode='42501'; end if;
 if new.content_type='post' then select p.author_id into v_target from public.posts p where p.id=new.content_id and private.can_view_post(p.author_id,p.visibility);
 elsif new.content_type='moment' then select m.creator_id into v_target from public.moments m where m.id=new.content_id and private.can_view_moment(m.id,m.creator_id,m.visibility,m.moderation_status);
 elsif new.content_type='story' then select s.author_id into v_target from public.stories s where s.id=new.content_id and private.can_view_story(s.id,s.author_id,s.visibility,s.expires_at,s.archive_enabled);
 elsif new.content_type='profile' then select p.id into v_target from public.profiles p where p.id=new.content_id;
 elsif new.content_type='message' then select m.sender_id into v_target from public.messages m join public.conversation_members cm on cm.conversation_id=m.conversation_id and cm.user_id=(select auth.uid()) where m.id=new.content_id and m.sender_id<>(select auth.uid());
 elsif new.content_type='group_message' then select m.sender_id into v_target from public.chat_group_messages m join public.chat_group_members gm on gm.group_id=m.group_id and gm.user_id=(select auth.uid()) and gm.status='active' where m.id=new.content_id and m.sender_id<>(select auth.uid());
 elsif new.content_type='community_message' then select m.sender_id into v_target from public.community_messages m join public.community_members cm on cm.community_id=m.community_id and cm.user_id=(select auth.uid()) and cm.status='active' where m.id=new.content_id and m.sender_id<>(select auth.uid()); end if;
 if v_target is null or v_target=(select auth.uid()) then raise exception 'The reported content is unavailable or cannot be reported by this account' using errcode='42501'; end if;
 if new.reported_user_id is not null and new.reported_user_id<>v_target then raise exception 'Reported account does not match the content owner' using errcode='22023'; end if;
 new.reported_user_id:=v_target; return new;
end; $$;
revoke all on function private.validate_content_report() from public,anon,authenticated;
create trigger connectly_validate_content_report before insert on public.content_reports for each row execute function private.validate_content_report();

create or replace function public.connectly_claim_e2ee_bundle(p_user_id uuid,p_device_id integer)
returns jsonb language plpgsql security definer set search_path=''
as $$ declare v_me uuid := (select auth.uid()); v_row public.e2ee_devices%rowtype; v_prekey jsonb;
begin
 if v_me is null then raise exception 'Authentication required' using errcode='28000'; end if;
 if p_user_id is null or p_device_id is null or p_user_id=v_me then raise exception 'Invalid key bundle target' using errcode='22023'; end if;
 if private.is_blocked_between(p_user_id) then raise exception 'Key bundle unavailable' using errcode='42501'; end if;
 if exists(select 1 from public.profiles p where p.id=p_user_id and p.is_private) and not exists(select 1 from public.user_follows f where f.follower_id=v_me and f.followed_id=p_user_id and f.status='accepted') then raise exception 'Key bundle unavailable' using errcode='42501'; end if;
 perform private.consume_rate_limit(v_me,'e2ee_bundle',30,3600);
 select * into v_row from public.e2ee_devices where user_id=p_user_id and device_id=p_device_id and is_active for update;
 if not found then raise exception 'Key bundle unavailable' using errcode='P0002'; end if;
 select e.value into v_prekey from jsonb_array_elements(v_row.one_time_prekeys) e(value) limit 1;
 if v_prekey is not null then update public.e2ee_devices set one_time_prekeys=coalesce((select jsonb_agg(e.value) from jsonb_array_elements(v_row.one_time_prekeys) with ordinality e(value,ord) where e.ord>1),'[]'::jsonb),updated_at=now() where user_id=p_user_id and device_id=p_device_id; end if;
 return jsonb_build_object('user_id',v_row.user_id,'device_id',v_row.device_id,'registration_id',v_row.registration_id,'identity_key',v_row.identity_key,'signed_pre_key_id',v_row.signed_pre_key_id,'signed_pre_key_public',v_row.signed_pre_key_public,'signed_pre_key_signature',v_row.signed_pre_key_signature,'kyber_pre_key_id',v_row.kyber_pre_key_id,'kyber_pre_key_public',v_row.kyber_pre_key_public,'kyber_pre_key_signature',v_row.kyber_pre_key_signature,'one_time_prekey',v_prekey);
end; $$;
revoke all on function public.connectly_claim_e2ee_bundle(uuid,integer) from public,anon;
grant execute on function public.connectly_claim_e2ee_bundle(uuid,integer) to authenticated;

create or replace function public.connectly_moderate_report(p_report_type text,p_report_id uuid,p_action text,p_reason text default '',p_suspend_hours integer default 24)
returns void language plpgsql security definer set search_path=''
as $$ declare v_moderator uuid := (select auth.uid()); v_target uuid; v_content_type text; v_content_id uuid; v_message_id uuid;
begin
 if v_moderator is null or not private.is_platform_moderator() then raise exception 'Moderator access required' using errcode='42501'; end if;
 if p_action not in ('reviewed','warned','content_removed','user_suspended','user_banned','dismissed','referred') then raise exception 'Unsupported moderation action' using errcode='22023'; end if;
 if p_suspend_hours<1 or p_suspend_hours>720 then raise exception 'Suspension duration must be 1–720 hours' using errcode='22023'; end if;
 if p_report_type='user' then select reported_user_id into v_target from public.user_reports where id=p_report_id; if v_target is null then raise exception 'Report not found' using errcode='P0002'; end if; update public.user_reports set status=case when p_action='dismissed' then 'dismissed' when p_action in ('content_removed','user_suspended','user_banned') then 'actioned' else 'in_review' end,updated_at=now() where id=p_report_id;
 elsif p_report_type='content' then select reported_user_id,content_type,content_id into v_target,v_content_type,v_content_id from public.content_reports where id=p_report_id; if v_content_type is null then raise exception 'Report not found' using errcode='P0002'; end if; update public.content_reports set status=case when p_action='dismissed' then 'dismissed' when p_action in ('content_removed','user_banned','user_suspended') then 'actioned' else 'in_review' end,updated_at=now() where id=p_report_id; if p_action='content_removed' then if v_content_type='post' then update public.posts set moderation_status='removed' where id=v_content_id; elsif v_content_type='moment' then update public.moments set moderation_status='removed' where id=v_content_id; elsif v_content_type='story' then update public.stories set moderation_status='removed' where id=v_content_id; end if; end if;
 elsif p_report_type='moment' then select m.creator_id,m.id into v_target,v_content_id from public.moment_reports r join public.moments m on m.id=r.moment_id where r.id=p_report_id; if v_content_id is null then raise exception 'Report not found' using errcode='P0002'; end if; update public.moment_reports set status=case when p_action='dismissed' then 'dismissed' when p_action='content_removed' then 'actioned' else 'reviewed' end where id=p_report_id; if p_action='content_removed' then update public.moments set moderation_status='removed' where id=v_content_id; end if;
 elsif p_report_type='community' then select reported_user_id,message_id into v_target,v_message_id from public.community_reports where id=p_report_id; if not found then raise exception 'Report not found' using errcode='P0002'; end if; update public.community_reports set status=case when p_action='dismissed' then 'dismissed' when p_action='content_removed' then 'actioned' else 'reviewed' end where id=p_report_id; if p_action='content_removed' and v_message_id is not null then update public.community_messages set deleted_at=now() where id=v_message_id; end if;
 else raise exception 'Unsupported report type' using errcode='22023'; end if;
 if p_action in ('user_suspended','user_banned') then if v_target is null then raise exception 'This report has no target user' using errcode='22023'; end if; insert into private.account_restrictions(user_id,restriction_type,reason,starts_at,expires_at,created_by) values(v_target,case when p_action='user_banned' then 'banned' else 'suspended' end,left(coalesce(p_reason,''),1000),now(),case when p_action='user_banned' then null else now()+make_interval(hours=>p_suspend_hours) end,v_moderator) on conflict(user_id) do update set restriction_type=excluded.restriction_type,reason=excluded.reason,starts_at=now(),expires_at=excluded.expires_at,created_by=v_moderator; end if;
 insert into public.moderation_actions(moderator_id,report_type,report_id,action,reason) values(v_moderator,p_report_type,p_report_id,p_action,left(coalesce(p_reason,''),2000));
end; $$;
revoke all on function public.connectly_moderate_report(text,uuid,text,text,integer) from public,anon;
grant execute on function public.connectly_moderate_report(text,uuid,text,text,integer) to authenticated;

create or replace function public.connectly_export_my_data()
returns jsonb language plpgsql stable security invoker set search_path=public,pg_catalog
as $$ declare v_uid uuid := (select auth.uid()); begin
 if v_uid is null then raise exception 'Authentication required' using errcode='28000'; end if;
 return jsonb_build_object('exported_at',now(),'account',coalesce((select to_jsonb(p) from public.profiles p where p.id=v_uid),'{}'::jsonb),'privacy_settings',coalesce((select to_jsonb(ps) from public.privacy_settings ps where ps.user_id=v_uid),'{}'::jsonb),'posts',coalesce((select jsonb_agg(to_jsonb(x) order by x.created_at desc) from (select p.* from public.posts p where p.author_id=v_uid order by p.created_at desc limit 5000)x),'[]'::jsonb),'post_comments',coalesce((select jsonb_agg(to_jsonb(x) order by x.created_at desc) from (select c.* from public.post_comments c where c.author_id=v_uid order by c.created_at desc limit 5000)x),'[]'::jsonb),'moments',coalesce((select jsonb_agg(to_jsonb(x) order by x.created_at desc) from (select m.* from public.moments m where m.creator_id=v_uid order by m.created_at desc limit 5000)x),'[]'::jsonb),'stories',coalesce((select jsonb_agg(to_jsonb(x) order by x.created_at desc) from (select s.* from public.stories s where s.author_id=v_uid order by s.created_at desc limit 5000)x),'[]'::jsonb),'follows',coalesce((select jsonb_agg(to_jsonb(x)) from public.user_follows x where x.follower_id=v_uid or x.followed_id=v_uid),'[]'::jsonb),'blocks',coalesce((select jsonb_agg(to_jsonb(x)) from public.user_blocks x where x.blocker_id=v_uid),'[]'::jsonb),'restrictions',coalesce((select jsonb_agg(to_jsonb(x)) from public.user_restrictions x where x.restrictor_id=v_uid or x.restricted_id=v_uid),'[]'::jsonb),'direct_messages',coalesce((select jsonb_agg(to_jsonb(x) order by x.created_at desc) from (select m.* from public.messages m join public.conversation_members cm on cm.conversation_id=m.conversation_id where cm.user_id=v_uid order by m.created_at desc limit 5000)x),'[]'::jsonb),'group_messages',coalesce((select jsonb_agg(to_jsonb(x) order by x.created_at desc) from (select m.* from public.chat_group_messages m where m.group_id in (select gm.group_id from public.chat_group_members gm where gm.user_id=v_uid and gm.status='active') order by m.created_at desc limit 5000)x),'[]'::jsonb),'community_messages',coalesce((select jsonb_agg(to_jsonb(x) order by x.created_at desc) from (select m.* from public.community_messages m where m.community_id in (select cm.community_id from public.community_members cm where cm.user_id=v_uid and cm.status='active') order by m.created_at desc limit 5000)x),'[]'::jsonb),'journal_folders',coalesce((select jsonb_agg(to_jsonb(x)) from public.journal_folders x where x.owner_id=v_uid),'[]'::jsonb),'journal_documents',coalesce((select jsonb_agg(to_jsonb(x) order by x.updated_at desc) from (select d.* from public.journal_documents d where d.owner_id=v_uid order by d.updated_at desc limit 5000)x),'[]'::jsonb),'journal_attachments',coalesce((select jsonb_agg(to_jsonb(x)) from public.journal_attachments x where x.owner_id=v_uid),'[]'::jsonb),'device_sessions',coalesce((select jsonb_agg(to_jsonb(x)) from public.device_sessions x where x.user_id=v_uid),'[]'::jsonb),'user_reports',coalesce((select jsonb_agg(to_jsonb(x)) from public.user_reports x where x.reporter_id=v_uid),'[]'::jsonb),'content_reports',coalesce((select jsonb_agg(to_jsonb(x)) from public.content_reports x where x.reporter_id=v_uid),'[]'::jsonb));
end; $$;
revoke all on function public.connectly_export_my_data() from public,anon;
grant execute on function public.connectly_export_my_data() to authenticated;
