create table public.privacy_settings (
 user_id uuid primary key references public.profiles(id) on delete cascade,
 show_activity_status boolean not null default false,
 read_receipts_enabled boolean not null default true,
 allow_messages_from text not null default 'anyone' check(allow_messages_from in ('anyone','followers','nobody')),
 allow_mentions_from text not null default 'anyone' check(allow_mentions_from in ('anyone','followers','nobody')),
 allow_tagging_from text not null default 'followers' check(allow_tagging_from in ('anyone','followers','nobody')),
 updated_at timestamptz not null default now()
);
alter table public.privacy_settings enable row level security;
revoke all on public.privacy_settings from public,anon;
grant select,insert,update on public.privacy_settings to authenticated;
create policy privacy_settings_read_own on public.privacy_settings for select to authenticated using(user_id=(select auth.uid()));
create policy privacy_settings_insert_own on public.privacy_settings for insert to authenticated with check(user_id=(select auth.uid()));
create policy privacy_settings_update_own on public.privacy_settings for update to authenticated using(user_id=(select auth.uid())) with check(user_id=(select auth.uid()));

create table public.device_sessions (
 id uuid primary key default gen_random_uuid(), user_id uuid not null references public.profiles(id) on delete cascade,
 device_id uuid not null, auth_session_id uuid not null,
 platform text not null check(platform in ('android','ios','windows','macos','linux','web','unknown')),
 device_name text not null check(char_length(device_name) between 2 and 80),
 created_at timestamptz not null default now(), last_seen_at timestamptz not null default now(), revoked_at timestamptz,
 unique(user_id,auth_session_id)
);
create index device_sessions_user_last_seen_idx on public.device_sessions(user_id,last_seen_at desc);
alter table public.device_sessions enable row level security;
revoke all on public.device_sessions from public,anon;
grant select,insert,update,delete on public.device_sessions to authenticated;
create policy device_sessions_read_own on public.device_sessions for select to authenticated using(user_id=(select auth.uid()));
create policy device_sessions_insert_own on public.device_sessions for insert to authenticated with check(user_id=(select auth.uid()));
create policy device_sessions_update_own on public.device_sessions for update to authenticated using(user_id=(select auth.uid())) with check(user_id=(select auth.uid()));
create policy device_sessions_delete_own on public.device_sessions for delete to authenticated using(user_id=(select auth.uid()));

create table public.user_reports (
 id uuid primary key default gen_random_uuid(), reporter_id uuid not null references public.profiles(id) on delete cascade,
 reported_user_id uuid not null references public.profiles(id) on delete cascade,
 reason text not null check(reason in ('spam','harassment','impersonation','hate','violence','sexual_content','scam','underage_safety','other')),
 details text not null default '' check(char_length(details)<=2000), status text not null default 'open' check(status in ('open','in_review','actioned','dismissed')),
 created_at timestamptz not null default now(), updated_at timestamptz not null default now(), check(reporter_id<>reported_user_id)
);
create index user_reports_queue_idx on public.user_reports(status,created_at desc);
alter table public.user_reports enable row level security;
revoke all on public.user_reports from public,anon;
grant select,insert,update on public.user_reports to authenticated;
create policy user_reports_insert_own on public.user_reports for insert to authenticated with check(reporter_id=(select auth.uid()));
create policy user_reports_read_reporter_or_moderator on public.user_reports for select to authenticated using(reporter_id=(select auth.uid()) or private.is_platform_moderator());
create policy user_reports_moderator_update on public.user_reports for update to authenticated using(private.is_platform_moderator()) with check(private.is_platform_moderator());

create table public.content_reports (
 id uuid primary key default gen_random_uuid(), reporter_id uuid not null references public.profiles(id) on delete cascade,
 content_type text not null check(content_type in ('post','moment','story','message','group_message','community_message','profile')),
 content_id uuid not null, reported_user_id uuid references public.profiles(id) on delete set null,
 reason text not null check(reason in ('spam','harassment','hate','violence','sexual_content','scam','misinformation','copyright','privacy_violation','other')),
 details text not null default '' check(char_length(details)<=2000), evidence_text text not null default '' check(char_length(evidence_text)<=3000),
 status text not null default 'open' check(status in ('open','in_review','actioned','dismissed')),
 created_at timestamptz not null default now(), updated_at timestamptz not null default now()
);
create index content_reports_queue_idx on public.content_reports(status,created_at desc);
create index content_reports_content_idx on public.content_reports(content_type,content_id);
alter table public.content_reports enable row level security;
revoke all on public.content_reports from public,anon;
grant select,insert,update on public.content_reports to authenticated;
create policy content_reports_insert_own on public.content_reports for insert to authenticated with check(reporter_id=(select auth.uid()));
create policy content_reports_read_reporter_or_moderator on public.content_reports for select to authenticated using(reporter_id=(select auth.uid()) or private.is_platform_moderator());
create policy content_reports_moderator_update on public.content_reports for update to authenticated using(private.is_platform_moderator()) with check(private.is_platform_moderator());

create table public.moderation_actions (
 id uuid primary key default gen_random_uuid(), moderator_id uuid not null references public.profiles(id) on delete restrict,
 report_type text not null check(report_type in ('user','content','moment','community')),
 report_id uuid not null, action text not null check(action in ('reviewed','warned','content_removed','user_suspended','user_banned','dismissed','referred')),
 reason text not null default '' check(char_length(reason)<=2000), created_at timestamptz not null default now()
);
create index moderation_actions_report_idx on public.moderation_actions(report_type,report_id,created_at desc);
alter table public.moderation_actions enable row level security;
revoke all on public.moderation_actions from public,anon;
grant select,insert on public.moderation_actions to authenticated;
create policy moderation_actions_moderator_read on public.moderation_actions for select to authenticated using(private.is_platform_moderator());
create policy moderation_actions_moderator_insert on public.moderation_actions for insert to authenticated with check(moderator_id=(select auth.uid()) and private.is_platform_moderator());

create table public.account_data_requests (
 id uuid primary key default gen_random_uuid(), user_id uuid not null references public.profiles(id) on delete cascade,
 request_type text not null check(request_type in ('export','deletion')),
 status text not null default 'pending' check(status in ('pending','processing','completed','rejected')),
 requested_at timestamptz not null default now(), completed_at timestamptz, notes text not null default '' check(char_length(notes)<=2000)
);
create index account_data_requests_user_idx on public.account_data_requests(user_id,requested_at desc);
alter table public.account_data_requests enable row level security;
revoke all on public.account_data_requests from public,anon;
grant select,insert,update on public.account_data_requests to authenticated;
create policy account_data_requests_own_read on public.account_data_requests for select to authenticated using(user_id=(select auth.uid()));
create policy account_data_requests_own_insert on public.account_data_requests for insert to authenticated with check(user_id=(select auth.uid()));
create policy account_data_requests_moderator_read on public.account_data_requests for select to authenticated using(private.is_platform_moderator());
create policy account_data_requests_moderator_update on public.account_data_requests for update to authenticated using(private.is_platform_moderator()) with check(private.is_platform_moderator());
