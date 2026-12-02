create or replace function public.connectly_review_moderation_appeal(p_appeal_id uuid,p_decision text,p_reason text)
returns uuid language plpgsql security definer set search_path=''
as $$
declare v_reviewer uuid:=(select auth.uid()); v_action public.moderation_actions%rowtype; v_appeal public.moderation_appeals%rowtype;
begin
 if v_reviewer is null or not private.is_appeals_reviewer() then raise exception 'Appeals reviewer access required' using errcode='42501'; end if;
 if p_decision not in ('upheld','overturned','dismissed') then raise exception 'Invalid appeal decision' using errcode='22023'; end if;
 if char_length(btrim(coalesce(p_reason,'')))<10 or char_length(p_reason)>3000 then raise exception 'Provide a decision reason of 10–3000 characters.' using errcode='22023'; end if;
 select * into v_appeal from public.moderation_appeals where id=p_appeal_id for update;
 if not found or v_appeal.status='resolved' then raise exception 'Appeal is not available for review.' using errcode='P0002'; end if;
 select * into v_action from public.moderation_actions where id=v_appeal.moderation_action_id;
 if v_action.moderator_id=v_reviewer then raise exception 'Original moderator cannot review this appeal.' using errcode='42501'; end if;
 update public.moderation_appeals set status='resolved',decision=p_decision,decision_reason=left(btrim(p_reason),3000),reviewer_id=v_reviewer,reviewed_at=now() where id=p_appeal_id;
 if p_decision='overturned' then
  if v_action.action in ('user_banned','user_suspended') and v_action.target_user_id is not null then delete from private.account_restrictions where user_id=v_action.target_user_id; end if;
  if v_action.report_type='content' then
   update public.content_reports set status='dismissed',updated_at=now() where id=v_action.report_id;
   update public.posts p set moderation_status='visible' from public.content_reports r where r.id=v_action.report_id and r.content_type='post' and p.id=r.content_id;
   update public.moments p set moderation_status='visible' from public.content_reports r where r.id=v_action.report_id and r.content_type='moment' and p.id=r.content_id;
   update public.stories p set moderation_status='visible' from public.content_reports r where r.id=v_action.report_id and r.content_type='story' and p.id=r.content_id;
   update public.chat_group_messages p set deleted_at=null from public.content_reports r where r.id=v_action.report_id and r.content_type='group_message' and p.id=r.content_id;
   update public.community_messages p set deleted_at=null from public.content_reports r where r.id=v_action.report_id and r.content_type='community_message' and p.id=r.content_id;
  elsif v_action.report_type='moment' then update public.moments m set moderation_status='visible' from public.moment_reports r where r.id=v_action.report_id and m.id=r.moment_id; update public.moment_reports set status='dismissed' where id=v_action.report_id;
  elsif v_action.report_type='community' then update public.community_messages m set deleted_at=null from public.community_reports r where r.id=v_action.report_id and m.id=r.message_id; update public.community_reports set status='dismissed' where id=v_action.report_id;
  elsif v_action.report_type='user' then update public.user_reports set status='dismissed',updated_at=now() where id=v_action.report_id; end if;
 end if;
 insert into public.moderation_actions(moderator_id,report_type,report_id,action,reason,target_user_id) values(v_reviewer,'user',p_appeal_id,case when p_decision='overturned' then 'user_restored' else 'reviewed' end,'Appeal decision: '||p_decision||'. '||left(p_reason,1800),v_appeal.appellant_id);
 return v_appeal.appellant_id;
end; $$;
revoke all on function public.connectly_review_moderation_appeal(uuid,text,text) from public,anon;
grant execute on function public.connectly_review_moderation_appeal(uuid,text,text) to authenticated;
