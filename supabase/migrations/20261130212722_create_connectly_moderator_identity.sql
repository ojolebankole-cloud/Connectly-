create table if not exists private.platform_moderators (
  user_id uuid primary key references auth.users(id) on delete cascade,
  granted_at timestamptz not null default now(),
  granted_by uuid references auth.users(id) on delete set null
);
alter table private.platform_moderators enable row level security;
revoke all on private.platform_moderators from public,anon,authenticated;
create or replace function private.is_platform_moderator()
returns boolean language sql stable security definer set search_path=''
as $$ select exists(select 1 from private.platform_moderators m where m.user_id=(select auth.uid())); $$;
revoke all on function private.is_platform_moderator() from public,anon;
grant execute on function private.is_platform_moderator() to authenticated;
