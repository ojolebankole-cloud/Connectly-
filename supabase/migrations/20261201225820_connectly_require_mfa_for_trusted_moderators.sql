create or replace function private.is_platform_moderator()
returns boolean language sql stable security definer set search_path=''
as $$ select coalesce((select auth.jwt()->>'aal'),'aal1')='aal2' and exists(select 1 from private.platform_moderators m where m.user_id=(select auth.uid()) and m.active and m.role in ('owner','lead_moderator','moderator')); $$;
revoke all on function private.is_platform_moderator() from public,anon;
grant execute on function private.is_platform_moderator() to authenticated;
create or replace function private.is_appeals_reviewer()
returns boolean language sql stable security definer set search_path=''
as $$ select coalesce((select auth.jwt()->>'aal'),'aal1')='aal2' and exists(select 1 from private.platform_moderators m where m.user_id=(select auth.uid()) and m.active and m.role in ('owner','lead_moderator','appeals_reviewer')); $$;
revoke all on function private.is_appeals_reviewer() from public,anon;
grant execute on function private.is_appeals_reviewer() to authenticated;
create or replace function private.is_platform_admin()
returns boolean language sql stable security definer set search_path=''
as $$ select coalesce((select auth.jwt()->>'aal'),'aal1')='aal2' and exists(select 1 from private.platform_moderators m where m.user_id=(select auth.uid()) and m.active and m.role in ('owner','lead_moderator')); $$;
revoke all on function private.is_platform_admin() from public,anon;
grant execute on function private.is_platform_admin() to authenticated;
create or replace function public.connectly_claim_platform_owner(p_bootstrap_token text)
returns void language plpgsql security definer set search_path=''
as $$ declare v_user uuid:=(select auth.uid()); v_hash bytea; begin
 if v_user is null then raise exception 'Sign in before claiming platform ownership.' using errcode='28000'; end if;
 if coalesce((select auth.jwt()->>'aal'),'aal1')<>'aal2' then raise exception 'Verify a second factor before claiming platform ownership.' using errcode='42501'; end if;
 if exists(select 1 from private.platform_moderators where active) then raise exception 'Platform owner has already been provisioned.' using errcode='42501'; end if;
 select token_hash into v_hash from private.moderator_bootstrap where singleton and expires_at>now() for update;
 if v_hash is null or extensions.digest(convert_to(coalesce(p_bootstrap_token,''),'UTF8'),'sha256')<>v_hash then raise exception 'Bootstrap token is invalid or expired.' using errcode='42501'; end if;
 insert into private.platform_moderators(user_id,role,active,granted_by) values(v_user,'owner',true,null);
 delete from private.moderator_bootstrap where singleton;
end; $$;
revoke all on function public.connectly_claim_platform_owner(text) from public,anon;
grant execute on function public.connectly_claim_platform_owner(text) to authenticated;
