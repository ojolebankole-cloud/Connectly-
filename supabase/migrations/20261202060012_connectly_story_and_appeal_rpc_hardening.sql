-- Keep SECURITY DEFINER implementations in the non-exposed private schema.
-- Public RPCs remain SECURITY INVOKER and only delegate to guarded internals.
create or replace function private.connectly_create_story_reply(p_story_id uuid, p_body text)
returns table(reply_id uuid, conversation_id uuid, message_id uuid)
language plpgsql security definer set search_path = ''
as $$
declare
  v_user uuid := (select auth.uid());
  v_story public.stories%rowtype;
  v_a uuid; v_b uuid; v_conversation uuid; v_reply uuid; v_message uuid;
  v_text text := btrim(coalesce(p_body, ''));
begin
  if v_user is null then raise exception 'Sign in to reply.' using errcode='28000'; end if;
  if char_length(v_text)<1 or char_length(v_text)>1000 then raise exception 'Replies must contain 1–1,000 characters.' using errcode='22023'; end if;
  select * into v_story from public.stories where id=p_story_id for share;
  if not found or not private.can_reply_to_story(v_story.id,v_story.author_id,v_story.visibility,v_story.expires_at,v_story.reply_mode,v_story.archive_enabled) then
    raise exception 'This story is no longer available for replies.' using errcode='42501';
  end if;
  if exists(select 1 from public.user_blocks b where (b.blocker_id=v_user and b.blocked_id=v_story.author_id) or (b.blocker_id=v_story.author_id and b.blocked_id=v_user)) then
    raise exception 'Story replies are unavailable for this user.' using errcode='42501';
  end if;
  v_a:=least(v_user,v_story.author_id); v_b:=greatest(v_user,v_story.author_id);
  insert into public.conversations(user_a,user_b) values(v_a,v_b) on conflict(user_a,user_b) do nothing;
  select id into v_conversation from public.conversations where user_a=v_a and user_b=v_b;
  insert into public.conversation_members(conversation_id,user_id) values(v_conversation,v_user),(v_conversation,v_story.author_id) on conflict do nothing;
  insert into public.story_replies(story_id,author_id,body,conversation_id) values(p_story_id,v_user,v_text,v_conversation) returning id into v_reply;
  insert into public.messages(conversation_id,sender_id,body,message_type,story_reply,story_context)
    values(v_conversation,v_user,v_text,'text',true,left(coalesce(v_story.caption,''),1200)) returning id into v_message;
  update public.story_replies set message_id=v_message where id=v_reply;
  return query select v_reply,v_conversation,v_message;
end;
$$;
revoke all on function private.connectly_create_story_reply(uuid,text) from public,anon;
grant execute on function private.connectly_create_story_reply(uuid,text) to authenticated;
create or replace function public.connectly_create_story_reply(p_story_id uuid,p_body text)
returns table(reply_id uuid,conversation_id uuid,message_id uuid)
language sql security invoker set search_path=''
as $$ select * from private.connectly_create_story_reply(p_story_id,p_body); $$;
revoke all on function public.connectly_create_story_reply(uuid,text) from public,anon;
grant execute on function public.connectly_create_story_reply(uuid,text) to authenticated;

create or replace function private.connectly_claim_moderation_appeal(p_appeal_id uuid)
returns boolean language plpgsql security definer set search_path=''
as $$
declare v_reviewer uuid:=(select auth.uid()); v_appeal public.moderation_appeals%rowtype; v_action public.moderation_actions%rowtype;
begin
  if v_reviewer is null or not private.is_appeals_reviewer() then raise exception 'Appeals reviewer access required.' using errcode='42501'; end if;
  select * into v_appeal from public.moderation_appeals where id=p_appeal_id for update;
  if not found or v_appeal.status='resolved' then raise exception 'This appeal is no longer available.' using errcode='P0002'; end if;
  if v_appeal.status='in_review' then
    if v_appeal.reviewer_id=v_reviewer then return true; end if;
    raise exception 'Another reviewer has already claimed this appeal.' using errcode='55P03';
  end if;
  select * into v_action from public.moderation_actions where id=v_appeal.moderation_action_id;
  if v_action.moderator_id=v_reviewer then raise exception 'The original moderator cannot review this appeal.' using errcode='42501'; end if;
  update public.moderation_appeals set status='in_review',reviewer_id=v_reviewer,claimed_at=now() where id=p_appeal_id;
  return true;
end;
$$;
revoke all on function private.connectly_claim_moderation_appeal(uuid) from public,anon;
grant execute on function private.connectly_claim_moderation_appeal(uuid) to authenticated;
create or replace function public.connectly_claim_moderation_appeal(p_appeal_id uuid)
returns boolean language sql security invoker set search_path=''
as $$ select private.connectly_claim_moderation_appeal(p_appeal_id); $$;
revoke all on function public.connectly_claim_moderation_appeal(uuid) from public,anon;
grant execute on function public.connectly_claim_moderation_appeal(uuid) to authenticated;

create or replace function private.connectly_review_moderation_appeal(p_appeal_id uuid,p_decision text,p_reason text)
returns uuid language plpgsql security definer set search_path=''
as $$
declare v_reviewer uuid:=(select auth.uid()); v_action public.moderation_actions%rowtype; v_appeal public.moderation_appeals%rowtype;
begin
  if v_reviewer is null or not private.is_appeals_reviewer() then raise exception 'Appeals reviewer access required' using errcode='42501'; end if;
  if p_decision not in ('upheld','overturned','dismissed') then raise exception 'Invalid appeal decision' using errcode='22023'; end if;
  if char_length(btrim(coalesce(p_reason,'')))<10 or char_length(p_reason)>3000 then raise exception 'Provide a decision reason of 10–3,000 characters.' using errcode='22023'; end if;
  select * into v_appeal from public.moderation_appeals where id=p_appeal_id for update;
  if not found or v_appeal.status='resolved' then raise exception 'Appeal is not available for review.' using errcode='P0002'; end if;
  if v_appeal.status<>'in_review' or v_appeal.reviewer_id is distinct from v_reviewer then raise exception 'Claim this appeal before recording a decision.' using errcode='42501'; end if;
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
    elsif v_action.report_type='moment' then
      update public.moments m set moderation_status='visible' from public.moment_reports r where r.id=v_action.report_id and m.id=r.moment_id;
      update public.moment_reports set status='dismissed' where id=v_action.report_id;
    elsif v_action.report_type='community' then
      update public.community_messages m set deleted_at=null from public.community_reports r where r.id=v_action.report_id and m.id=r.message_id;
      update public.community_reports set status='dismissed' where id=v_action.report_id;
    elsif v_action.report_type='user' then
      update public.user_reports set status='dismissed',updated_at=now() where id=v_action.report_id;
    end if;
  end if;
  insert into public.moderation_actions(moderator_id,report_type,report_id,action,reason,target_user_id)
  values(v_reviewer,'user',p_appeal_id,case when p_decision='overturned' then 'user_restored' else 'reviewed' end,'Appeal decision: '||p_decision||'. '||left(p_reason,1800),v_appeal.appellant_id);
  return v_appeal.appellant_id;
end;
$$;
revoke all on function private.connectly_review_moderation_appeal(uuid,text,text) from public,anon;
grant execute on function private.connectly_review_moderation_appeal(uuid,text,text) to authenticated;
create or replace function public.connectly_review_moderation_appeal(p_appeal_id uuid,p_decision text,p_reason text)
returns uuid language sql security invoker set search_path=''
as $$ select private.connectly_review_moderation_appeal(p_appeal_id,p_decision,p_reason); $$;
revoke all on function public.connectly_review_moderation_appeal(uuid,text,text) from public,anon;
grant execute on function public.connectly_review_moderation_appeal(uuid,text,text) to authenticated;

create index if not exists story_replies_message_idx on public.story_replies(message_id);
create index if not exists moderation_appeals_reviewer_queue_idx on public.moderation_appeals(status,reviewer_id,created_at);
