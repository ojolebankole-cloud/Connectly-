create or replace function public.connectly_is_platform_moderator()
returns boolean language sql stable security invoker set search_path=''
as $$ select private.is_platform_moderator(); $$;
revoke all on function public.connectly_is_platform_moderator() from public,anon;
grant execute on function public.connectly_is_platform_moderator() to authenticated;
