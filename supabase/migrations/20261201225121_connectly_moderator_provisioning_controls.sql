create function public.connectly_provision_platform_moderator(p_user_id uuid,p_role text default 'moderator')
returns void language plpgsql security definer set search_path=''
as $$ declare v_actor uuid:=(select auth.uid()); begin
 if v_actor is null or not private.is_platform_admin() then raise exception 'Platform owner or lead moderator access required' using errcode='42501'; end if;
 if p_role not in ('lead_moderator','moderator','appeals_reviewer') then raise exception 'Invalid moderator role' using errcode='22023'; end if;
 if p_user_id is null or p_user_id=v_actor then raise exception 'Select another existing account.' using errcode='22023'; end if;
 insert into private.platform_moderators(user_id,role,active,granted_by) values(p_user_id,p_role,true,v_actor)
 on conflict(user_id) do update set role=excluded.role,active=true,granted_by=v_actor,granted_at=now();
end; $$;
revoke all on function public.connectly_provision_platform_moderator(uuid,text) from public,anon;
grant execute on function public.connectly_provision_platform_moderator(uuid,text) to authenticated;
create function public.connectly_revoke_platform_moderator(p_user_id uuid)
returns void language plpgsql security definer set search_path=''
as $$ begin
 if (select auth.uid()) is null or not private.is_platform_admin() then raise exception 'Platform owner or lead moderator access required' using errcode='42501'; end if;
 if exists(select 1 from private.platform_moderators where user_id=p_user_id and role='owner' and active) then raise exception 'Owner cannot be revoked through this operation.' using errcode='42501'; end if;
 update private.platform_moderators set active=false where user_id=p_user_id;
end; $$;
revoke all on function public.connectly_revoke_platform_moderator(uuid) from public,anon;
grant execute on function public.connectly_revoke_platform_moderator(uuid) to authenticated;
