create or replace function public.open_direct_conversation(p_other uuid)
returns uuid language plpgsql set search_path=''
as $$
declare me uuid := (select auth.uid()); participant_a uuid; participant_b uuid; cid uuid; message_rule text;
begin
 if me is null or p_other is null or p_other=me then raise exception 'Invalid conversation participants'; end if;
 if exists(select 1 from public.user_blocks x where (x.blocker_id=me and x.blocked_id=p_other) or (x.blocker_id=p_other and x.blocked_id=me)) then raise exception 'Messaging is unavailable for this user'; end if;
 select coalesce(ps.allow_messages_from,'anyone') into message_rule from public.privacy_settings ps where ps.user_id=p_other;
 if coalesce(message_rule,'anyone')='nobody' then raise exception 'This person is not accepting new messages'; end if;
 if coalesce(message_rule,'anyone')='followers' and not exists(select 1 from public.user_follows f where f.follower_id=me and f.followed_id=p_other and f.status='accepted') then raise exception 'Follow this person before messaging'; end if;
 participant_a:=least(me,p_other); participant_b:=greatest(me,p_other);
 select id into cid from public.conversations where user_a=participant_a and user_b=participant_b limit 1;
 if cid is null then insert into public.conversations(user_a,user_b) values(participant_a,participant_b) returning id into cid; insert into public.conversation_members(conversation_id,user_id) values(cid,me),(cid,p_other) on conflict do nothing; end if;
 return cid;
end; $$;
revoke all on function public.open_direct_conversation(uuid) from public,anon;
grant execute on function public.open_direct_conversation(uuid) to authenticated;

drop policy if exists "message send member" on public.messages;
create policy "message send member" on public.messages for insert to authenticated with check (
 sender_id=(select auth.uid())
 and exists(select 1 from public.conversation_members m where m.conversation_id=messages.conversation_id and m.user_id=(select auth.uid()))
 and not exists(select 1 from public.conversation_members a join public.conversation_members b on b.conversation_id=a.conversation_id join public.user_blocks x on (x.blocker_id=a.user_id and x.blocked_id=b.user_id) or (x.blocker_id=b.user_id and x.blocked_id=a.user_id) where a.conversation_id=messages.conversation_id and a.user_id=(select auth.uid()) and b.user_id<>a.user_id)
 and not exists(select 1 from public.conversations c join public.conversation_members o on o.conversation_id=c.id and o.user_id<>(select auth.uid()) join public.privacy_settings ps on ps.user_id=o.user_id where c.id=messages.conversation_id and ps.allow_messages_from='nobody')
 and not exists(select 1 from public.conversations c join public.conversation_members o on o.conversation_id=c.id and o.user_id<>(select auth.uid()) join public.privacy_settings ps on ps.user_id=o.user_id where c.id=messages.conversation_id and ps.allow_messages_from='followers' and not exists(select 1 from public.user_follows f where f.follower_id=(select auth.uid()) and f.followed_id=o.user_id and f.status='accepted'))
);

drop policy if exists "receipt update self" on public.message_receipts;
create policy "receipt update self" on public.message_receipts for update to authenticated using(user_id=(select auth.uid())) with check(user_id=(select auth.uid()) and (read_at is null or coalesce((select ps.read_receipts_enabled from public.privacy_settings ps where ps.user_id=(select auth.uid())),true)));

create table private.rate_limit_buckets(user_id uuid not null,action text not null,window_started_at timestamptz not null,request_count integer not null,primary key(user_id,action));
alter table private.rate_limit_buckets enable row level security;
revoke all on private.rate_limit_buckets from public,anon,authenticated;
create or replace function private.consume_rate_limit(p_user_id uuid,p_action text,p_max integer,p_window_seconds integer)
returns void language plpgsql security definer set search_path=''
as $$ declare v_count integer; begin
 insert into private.rate_limit_buckets(user_id,action,window_started_at,request_count) values(p_user_id,p_action,now(),1)
 on conflict(user_id,action) do update set window_started_at=case when private.rate_limit_buckets.window_started_at+make_interval(secs=>p_window_seconds)<=now() then now() else private.rate_limit_buckets.window_started_at end,request_count=case when private.rate_limit_buckets.window_started_at+make_interval(secs=>p_window_seconds)<=now() then 1 else private.rate_limit_buckets.request_count+1 end returning request_count into v_count;
 if v_count>p_max then raise exception 'Too many requests. Please wait before trying again.' using errcode='P0001'; end if;
end; $$;
revoke all on function private.consume_rate_limit(uuid,text,integer,integer) from public,anon,authenticated;
create or replace function private.enforce_write_rate_limit() returns trigger language plpgsql security definer set search_path=''
as $$ declare v_user uuid := (select auth.uid()); begin if v_user is null then return new; end if; perform private.consume_rate_limit(v_user,tg_argv[0],tg_argv[1]::integer,tg_argv[2]::integer); return new; end; $$;
revoke all on function private.enforce_write_rate_limit() from public,anon,authenticated;
create trigger connectly_limit_posts before insert on public.posts for each row execute function private.enforce_write_rate_limit('posts',8,600);
create trigger connectly_limit_post_comments before insert on public.post_comments for each row execute function private.enforce_write_rate_limit('comments',20,600);
create trigger connectly_limit_moments before insert on public.moments for each row execute function private.enforce_write_rate_limit('moments',5,600);
create trigger connectly_limit_moment_comments before insert on public.moment_comments for each row execute function private.enforce_write_rate_limit('comments',20,600);
create trigger connectly_limit_messages before insert on public.messages for each row execute function private.enforce_write_rate_limit('messages',60,60);
create trigger connectly_limit_group_messages before insert on public.chat_group_messages for each row execute function private.enforce_write_rate_limit('messages',60,60);
create trigger connectly_limit_community_messages before insert on public.community_messages for each row execute function private.enforce_write_rate_limit('messages',60,60);
create trigger connectly_limit_follows before insert on public.user_follows for each row execute function private.enforce_write_rate_limit('follows',30,3600);
create trigger connectly_limit_user_reports before insert on public.user_reports for each row execute function private.enforce_write_rate_limit('reports',5,3600);
create trigger connectly_limit_content_reports before insert on public.content_reports for each row execute function private.enforce_write_rate_limit('reports',5,3600);
create trigger connectly_limit_moment_reports before insert on public.moment_reports for each row execute function private.enforce_write_rate_limit('reports',5,3600);
create trigger connectly_limit_community_reports before insert on public.community_reports for each row execute function private.enforce_write_rate_limit('reports',5,3600);

create or replace function public.connectly_export_my_data()
returns jsonb language plpgsql stable security invoker set search_path=public,pg_catalog
as $$ declare v_uid uuid := (select auth.uid()); begin
 if v_uid is null then raise exception 'Authentication required' using errcode='28000'; end if;
 return jsonb_build_object('exported_at',now(),'account',coalesce((select to_jsonb(p) from public.profiles p where p.id=v_uid),'{}'::jsonb),'privacy_settings',coalesce((select to_jsonb(ps) from public.privacy_settings ps where ps.user_id=v_uid),'{}'::jsonb),'posts',coalesce((select jsonb_agg(to_jsonb(x) order by x.created_at desc) from (select p.* from public.posts p where p.author_id=v_uid order by p.created_at desc limit 5000)x),'[]'::jsonb),'post_comments',coalesce((select jsonb_agg(to_jsonb(x) order by x.created_at desc) from (select c.* from public.post_comments c where c.author_id=v_uid order by c.created_at desc limit 5000)x),'[]'::jsonb),'moments',coalesce((select jsonb_agg(to_jsonb(x) order by x.created_at desc) from (select m.* from public.moments m where m.creator_id=v_uid order by m.created_at desc limit 5000)x),'[]'::jsonb),'stories',coalesce((select jsonb_agg(to_jsonb(x) order by x.created_at desc) from (select s.* from public.stories s where s.author_id=v_uid order by s.created_at desc limit 5000)x),'[]'::jsonb),'follows',coalesce((select jsonb_agg(to_jsonb(x)) from public.user_follows x where x.follower_id=v_uid or x.followed_id=v_uid),'[]'::jsonb),'blocks',coalesce((select jsonb_agg(to_jsonb(x)) from public.user_blocks x where x.blocker_id=v_uid or x.blocked_id=v_uid),'[]'::jsonb),'restrictions',coalesce((select jsonb_agg(to_jsonb(x)) from public.user_restrictions x where x.restrictor_id=v_uid or x.restricted_id=v_uid),'[]'::jsonb),'messages',coalesce((select jsonb_agg(to_jsonb(x) order by x.created_at desc) from (select m.* from public.messages m join public.conversation_members cm on cm.conversation_id=m.conversation_id where cm.user_id=v_uid order by m.created_at desc limit 5000)x),'[]'::jsonb),'journal_documents',coalesce((select jsonb_agg(to_jsonb(x) order by x.updated_at desc) from (select d.* from public.journal_documents d where d.owner_id=v_uid order by d.updated_at desc limit 5000)x),'[]'::jsonb),'user_reports',coalesce((select jsonb_agg(to_jsonb(x)) from public.user_reports x where x.reporter_id=v_uid),'[]'::jsonb),'content_reports',coalesce((select jsonb_agg(to_jsonb(x)) from public.content_reports x where x.reporter_id=v_uid),'[]'::jsonb));
end; $$;
revoke all on function public.connectly_export_my_data() from public,anon;
grant execute on function public.connectly_export_my_data() to authenticated;
