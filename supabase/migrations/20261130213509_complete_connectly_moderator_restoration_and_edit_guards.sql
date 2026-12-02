alter table public.moderation_actions drop constraint moderation_actions_action_check;
alter table public.moderation_actions add constraint moderation_actions_action_check check(action in ('reviewed','warned','content_removed','user_suspended','user_banned','user_restored','dismissed','referred'));
create or replace function private.guard_restricted_account()
returns trigger language plpgsql security definer set search_path=''
as $$ declare v_user uuid := (select auth.uid()); begin
 if v_user is not null and private.is_account_restricted(v_user) then raise exception 'This account is restricted from editing published content.' using errcode='42501'; end if;
 return new;
end; $$;
revoke all on function private.guard_restricted_account() from public,anon,authenticated;
create trigger connectly_guard_post_edits before update on public.posts for each row execute function private.guard_restricted_account();
create trigger connectly_guard_moment_edits before update on public.moments for each row execute function private.guard_restricted_account();
create trigger connectly_guard_story_edits before update on public.stories for each row execute function private.guard_restricted_account();
create trigger connectly_guard_direct_message_edits before update on public.messages for each row execute function private.guard_restricted_account();
create trigger connectly_guard_group_message_edits before update on public.chat_group_messages for each row execute function private.guard_restricted_account();
create trigger connectly_guard_community_message_edits before update on public.community_messages for each row execute function private.guard_restricted_account();
-- The report moderation RPC is replaced in the following body to support user_restored.
create or replace function public.connectly_moderate_report(p_report_type text,p_report_id uuid,p_action text,p_reason text default '',p_suspend_hours integer default 24)
returns void language plpgsql security definer set search_path=''
as $$ declare v_moderator uuid := (select auth.uid()); v_target uuid; v_content_type text; v_content_id uuid; v_message_id uuid;
begin
 if v_moderator is null or not private.is_platform_moderator() then raise exception 'Moderator access required' using errcode='42501'; end if;
 if p_action not in ('reviewed','warned','content_removed','user_suspended','user_banned','user_restored','dismissed','referred') then raise exception 'Unsupported moderation action' using errcode='22023'; end if;
 if p_suspend_hours<1 or p_suspend_hours>720 then raise exception 'Suspension duration must be 1–720 hours' using errcode='22023'; end if;
 if p_report_type='user' then select reported_user_id into v_target from public.user_reports where id=p_report_id; if v_target is null then raise exception 'Report not found' using errcode='P0002'; end if; update public.user_reports set status=case when p_action='dismissed' then 'dismissed' when p_action in ('content_removed','user_suspended','user_banned','user_restored') then 'actioned' else 'in_review' end,updated_at=now() where id=p_report_id;
 elsif p_report_type='content' then select reported_user_id,content_type,content_id into v_target,v_content_type,v_content_id from public.content_reports where id=p_report_id; if v_content_type is null then raise exception 'Report not found' using errcode='P0002'; end if; update public.content_reports set status=case when p_action='dismissed' then 'dismissed' when p_action in ('content_removed','user_banned','user_suspended','user_restored') then 'actioned' else 'in_review' end,updated_at=now() where id=p_report_id; if p_action='content_removed' then if v_content_type='post' then update public.posts set moderation_status='removed' where id=v_content_id; elsif v_content_type='moment' then update public.moments set moderation_status='removed' where id=v_content_id; elsif v_content_type='story' then update public.stories set moderation_status='removed' where id=v_content_id; elsif v_content_type='group_message' then update public.chat_group_messages set deleted_at=now() where id=v_content_id; elsif v_content_type='community_message' then update public.community_messages set deleted_at=now() where id=v_content_id; end if; end if;
 elsif p_report_type='moment' then select m.creator_id,m.id into v_target,v_content_id from public.moment_reports r join public.moments m on m.id=r.moment_id where r.id=p_report_id; if v_content_id is null then raise exception 'Report not found' using errcode='P0002'; end if; update public.moment_reports set status=case when p_action='dismissed' then 'dismissed' when p_action='content_removed' then 'actioned' else 'reviewed' end where id=p_report_id; if p_action='content_removed' then update public.moments set moderation_status='removed' where id=v_content_id; end if;
 elsif p_report_type='community' then select reported_user_id,message_id into v_target,v_message_id from public.community_reports where id=p_report_id; if not found then raise exception 'Report not found' using errcode='P0002'; end if; update public.community_reports set status=case when p_action='dismissed' then 'dismissed' when p_action='content_removed' then 'actioned' else 'reviewed' end where id=p_report_id; if p_action='content_removed' and v_message_id is not null then update public.community_messages set deleted_at=now() where id=v_message_id; end if;
 else raise exception 'Unsupported report type' using errcode='22023'; end if;
 if p_action in ('user_suspended','user_banned') then if v_target is null then raise exception 'This report has no target user' using errcode='22023'; end if; insert into private.account_restrictions(user_id,restriction_type,reason,starts_at,expires_at,created_by) values(v_target,case when p_action='user_banned' then 'banned' else 'suspended' end,left(coalesce(p_reason,''),1000),now(),case when p_action='user_banned' then null else now()+make_interval(hours=>p_suspend_hours) end,v_moderator) on conflict(user_id) do update set restriction_type=excluded.restriction_type,reason=excluded.reason,starts_at=now(),expires_at=excluded.expires_at,created_by=v_moderator;
 elsif p_action='user_restored' then if v_target is null then raise exception 'This report has no target user' using errcode='22023'; end if; delete from private.account_restrictions where user_id=v_target; end if;
 insert into public.moderation_actions(moderator_id,report_type,report_id,action,reason) values(v_moderator,p_report_type,p_report_id,p_action,left(coalesce(p_reason,''),2000));
end; $$;
revoke all on function public.connectly_moderate_report(text,uuid,text,text,integer) from public,anon;
grant execute on function public.connectly_moderate_report(text,uuid,text,text,integer) to authenticated;
