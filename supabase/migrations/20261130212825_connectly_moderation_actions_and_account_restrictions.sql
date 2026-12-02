create table private.account_restrictions (
 user_id uuid primary key references auth.users(id) on delete cascade,
 restriction_type text not null check(restriction_type in ('suspended','banned')),
 reason text not null default '', starts_at timestamptz not null default now(), expires_at timestamptz,
 created_by uuid not null references auth.users(id) on delete restrict,
 check((restriction_type='banned' and expires_at is null) or restriction_type='suspended')
);
alter table private.account_restrictions enable row level security;
revoke all on private.account_restrictions from public,anon,authenticated;
create or replace function private.is_account_restricted(p_user_id uuid)
returns boolean language sql stable security definer set search_path=''
as $$ select exists(select 1 from private.account_restrictions r where r.user_id=p_user_id and (r.restriction_type='banned' or r.expires_at>now())); $$;
revoke all on function private.is_account_restricted(uuid) from public,anon,authenticated;

alter table public.posts add column moderation_status text not null default 'visible' check(moderation_status in ('visible','hidden','removed'));
drop policy if exists posts_read_visible on public.posts;
create policy posts_read_visible on public.posts for select to authenticated using((moderation_status='visible' and private.can_view_post(author_id,visibility)) or author_id=(select auth.uid()));
create policy posts_platform_moderator_update on public.posts for update to authenticated using(private.is_platform_moderator()) with check(private.is_platform_moderator());
alter table public.stories add column moderation_status text not null default 'visible' check(moderation_status in ('visible','hidden','removed'));
drop policy if exists stories_read_visible_or_owner on public.stories;
create policy stories_read_visible_or_owner on public.stories for select to authenticated using((moderation_status='visible' and private.can_view_story(id,author_id,visibility,expires_at,archive_enabled)) or author_id=(select auth.uid()));
create policy stories_platform_moderator_update on public.stories for update to authenticated using(private.is_platform_moderator()) with check(private.is_platform_moderator());
create policy moments_platform_moderator_update on public.moments for update to authenticated using(private.is_platform_moderator()) with check(private.is_platform_moderator());
create policy moment_reports_platform_moderator_read on public.moment_reports for select to authenticated using(private.is_platform_moderator());
create policy moment_reports_platform_moderator_update on public.moment_reports for update to authenticated using(private.is_platform_moderator()) with check(private.is_platform_moderator());

create or replace function private.enforce_write_rate_limit()
returns trigger language plpgsql security definer set search_path=''
as $$ declare v_user uuid := (select auth.uid()); begin
 if v_user is null then return new; end if;
 if private.is_account_restricted(v_user) then raise exception 'This account is temporarily restricted from creating content.' using errcode='42501'; end if;
 perform private.consume_rate_limit(v_user,tg_argv[0],tg_argv[1]::integer,tg_argv[2]::integer); return new;
end; $$;
revoke all on function private.enforce_write_rate_limit() from public,anon,authenticated;

create or replace function public.connectly_moderate_report(p_report_type text,p_report_id uuid,p_action text,p_reason text default '',p_suspend_hours integer default 24)
returns void language plpgsql security definer set search_path=''
as $$ declare v_moderator uuid := (select auth.uid()); v_target uuid; v_content_type text; v_content_id uuid; v_message_id uuid;
begin
 if v_moderator is null or not private.is_platform_moderator() then raise exception 'Moderator access required' using errcode='42501'; end if;
 if p_action not in ('reviewed','warned','content_removed','user_suspended','user_banned','dismissed','referred') then raise exception 'Unsupported moderation action' using errcode='22023'; end if;
 if p_suspend_hours<1 or p_suspend_hours>720 then raise exception 'Suspension duration must be 1–720 hours' using errcode='22023'; end if;
 if p_report_type='user' then
  select reported_user_id into v_target from public.user_reports where id=p_report_id;
  if v_target is null then raise exception 'Report not found' using errcode='P0002'; end if;
  update public.user_reports set status=case when p_action='dismissed' then 'dismissed' when p_action='content_removed' then 'actioned' else 'in_review' end,updated_at=now() where id=p_report_id;
 elsif p_report_type='content' then
  select reported_user_id,content_type,content_id into v_target,v_content_type,v_content_id from public.content_reports where id=p_report_id;
  if v_content_type is null then raise exception 'Report not found' using errcode='P0002'; end if;
  update public.content_reports set status=case when p_action='dismissed' then 'dismissed' when p_action in ('content_removed','user_banned','user_suspended') then 'actioned' else 'in_review' end,updated_at=now() where id=p_report_id;
  if p_action='content_removed' then
   if v_content_type='post' then update public.posts set moderation_status='removed' where id=v_content_id;
   elsif v_content_type='moment' then update public.moments set moderation_status='removed' where id=v_content_id;
   elsif v_content_type='story' then update public.stories set moderation_status='removed' where id=v_content_id; end if;
  end if;
 else raise exception 'Unsupported report type' using errcode='22023'; end if;
 if p_action in ('user_suspended','user_banned') then
  if v_target is null then raise exception 'This report has no target user' using errcode='22023'; end if;
  insert into private.account_restrictions(user_id,restriction_type,reason,starts_at,expires_at,created_by) values(v_target,case when p_action='user_banned' then 'banned' else 'suspended' end,left(coalesce(p_reason,''),1000),now(),case when p_action='user_banned' then null else now()+make_interval(hours=>p_suspend_hours) end,v_moderator)
  on conflict(user_id) do update set restriction_type=excluded.restriction_type,reason=excluded.reason,starts_at=now(),expires_at=excluded.expires_at,created_by=v_moderator;
 end if;
 insert into public.moderation_actions(moderator_id,report_type,report_id,action,reason) values(v_moderator,p_report_type,p_report_id,p_action,left(coalesce(p_reason,''),2000));
end; $$;
revoke all on function public.connectly_moderate_report(text,uuid,text,text,integer) from public,anon;
grant execute on function public.connectly_moderate_report(text,uuid,text,text,integer) to authenticated;
