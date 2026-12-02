create or replace function private.is_platform_moderator()
returns boolean language sql stable security definer set search_path=''
as $$ select coalesce((select auth.jwt()->>'aal'),'aal1')='aal2' and not private.is_account_restricted((select auth.uid())) and exists(select 1 from private.platform_moderators m where m.user_id=(select auth.uid()) and m.active and m.role in ('owner','lead_moderator','moderator')); $$;
revoke all on function private.is_platform_moderator() from public,anon;
grant execute on function private.is_platform_moderator() to authenticated;
create or replace function private.is_appeals_reviewer()
returns boolean language sql stable security definer set search_path=''
as $$ select coalesce((select auth.jwt()->>'aal'),'aal1')='aal2' and not private.is_account_restricted((select auth.uid())) and exists(select 1 from private.platform_moderators m where m.user_id=(select auth.uid()) and m.active and m.role in ('owner','lead_moderator','appeals_reviewer')); $$;
revoke all on function private.is_appeals_reviewer() from public,anon;
grant execute on function private.is_appeals_reviewer() to authenticated;
create or replace function private.is_platform_admin()
returns boolean language sql stable security definer set search_path=''
as $$ select coalesce((select auth.jwt()->>'aal'),'aal1')='aal2' and not private.is_account_restricted((select auth.uid())) and exists(select 1 from private.platform_moderators m where m.user_id=(select auth.uid()) and m.active and m.role in ('owner','lead_moderator')); $$;
revoke all on function private.is_platform_admin() from public,anon;
grant execute on function private.is_platform_admin() to authenticated;
