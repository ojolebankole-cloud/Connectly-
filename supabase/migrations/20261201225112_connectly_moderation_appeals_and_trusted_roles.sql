alter table private.platform_moderators add column if not exists role text not null default 'moderator' check(role in ('owner','lead_moderator','moderator','appeals_reviewer'));
alter table private.platform_moderators add column if not exists active boolean not null default true;
create or replace function private.is_platform_moderator()
returns boolean language sql stable security definer set search_path=''
as $$ select exists(select 1 from private.platform_moderators m where m.user_id=(select auth.uid()) and m.active and m.role in ('owner','lead_moderator','moderator')); $$;
revoke all on function private.is_platform_moderator() from public,anon;
grant execute on function private.is_platform_moderator() to authenticated;
create or replace function private.is_appeals_reviewer()
returns boolean language sql stable security definer set search_path=''
as $$ select exists(select 1 from private.platform_moderators m where m.user_id=(select auth.uid()) and m.active and m.role in ('owner','lead_moderator','appeals_reviewer')); $$;
revoke all on function private.is_appeals_reviewer() from public,anon;
grant execute on function private.is_appeals_reviewer() to authenticated;
create or replace function private.is_platform_admin()
returns boolean language sql stable security definer set search_path=''
as $$ select exists(select 1 from private.platform_moderators m where m.user_id=(select auth.uid()) and m.active and m.role in ('owner','lead_moderator')); $$;
revoke all on function private.is_platform_admin() from public,anon;
grant execute on function private.is_platform_admin() to authenticated;
create or replace function public.connectly_is_appeals_reviewer()
returns boolean language sql stable set search_path=''
as $$ select private.is_appeals_reviewer(); $$;
revoke all on function public.connectly_is_appeals_reviewer() from public,anon;
grant execute on function public.connectly_is_appeals_reviewer() to authenticated;
create or replace function public.connectly_is_platform_admin()
returns boolean language sql stable set search_path=''
as $$ select private.is_platform_admin(); $$;
revoke all on function public.connectly_is_platform_admin() from public,anon;
grant execute on function public.connectly_is_platform_admin() to authenticated;

alter table public.moderation_actions add column if not exists target_user_id uuid references auth.users(id) on delete set null;
drop policy if exists moderation_actions_target_read on public.moderation_actions;
create policy moderation_actions_target_read on public.moderation_actions for select to authenticated using(target_user_id=(select auth.uid()));
create table if not exists public.moderation_appeals(
 id uuid primary key default gen_random_uuid(), moderation_action_id uuid not null unique references public.moderation_actions(id) on delete restrict,
 appellant_id uuid not null references auth.users(id) on delete cascade,
 reason text not null check(char_length(btrim(reason)) between 20 and 3000),
 status text not null default 'pending' check(status in ('pending','in_review','resolved')),
 decision text check(decision in ('upheld','overturned','dismissed')),
 decision_reason text not null default '' check(char_length(decision_reason)<=3000),
 reviewer_id uuid references auth.users(id) on delete set null,
 created_at timestamptz not null default now(), reviewed_at timestamptz,
 check((status<>'resolved' and decision is null and reviewed_at is null) or (status='resolved' and decision is not null and reviewed_at is not null))
);
create index if not exists moderation_appeals_queue_idx on public.moderation_appeals(status,created_at);
alter table public.moderation_appeals enable row level security;
revoke all on public.moderation_appeals from public,anon;
grant select on public.moderation_appeals to authenticated;
create policy moderation_appeals_read_own_or_reviewer on public.moderation_appeals for select to authenticated using(appellant_id=(select auth.uid()) or private.is_appeals_reviewer());
