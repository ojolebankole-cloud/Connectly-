
-- Keep immutable identity fields and enforce the community/group permission switches.
create or replace function private.guard_group_member_identity()
returns trigger language plpgsql security invoker set search_path=''
as $$ begin
  if new.group_id is distinct from old.group_id or new.user_id is distinct from old.user_id or new.joined_at is distinct from old.joined_at then
    raise exception 'Group membership identity fields cannot be changed';
  end if;
  return new;
end $$;
create or replace function private.guard_community_member_identity()
returns trigger language plpgsql security invoker set search_path=''
as $$ begin
  if new.community_id is distinct from old.community_id or new.user_id is distinct from old.user_id or new.joined_at is distinct from old.joined_at then
    raise exception 'Community membership identity fields cannot be changed';
  end if;
  return new;
end $$;
create or replace function private.guard_group_message_identity()
returns trigger language plpgsql security invoker set search_path=''
as $$ begin
  if new.group_id is distinct from old.group_id or new.sender_id is distinct from old.sender_id or new.created_at is distinct from old.created_at then
    raise exception 'Group message identity fields cannot be changed';
  end if;
  return new;
end $$;
create or replace function private.guard_community_message_identity()
returns trigger language plpgsql security invoker set search_path=''
as $$ begin
  if new.community_id is distinct from old.community_id or new.channel_id is distinct from old.channel_id or new.sender_id is distinct from old.sender_id or new.created_at is distinct from old.created_at then
    raise exception 'Community message identity fields cannot be changed';
  end if;
  return new;
end $$;
create or replace function private.guard_group_owner_identity()
returns trigger language plpgsql security invoker set search_path=''
as $$ begin
  if new.owner_id is distinct from old.owner_id or new.created_at is distinct from old.created_at then
    raise exception 'Group ownership identity cannot be changed';
  end if;
  return new;
end $$;
create or replace function private.guard_community_owner_identity()
returns trigger language plpgsql security invoker set search_path=''
as $$ begin
  if new.owner_id is distinct from old.owner_id or new.created_at is distinct from old.created_at then
    raise exception 'Community ownership identity cannot be changed';
  end if;
  return new;
end $$;

drop trigger if exists guard_group_member_identity on public.chat_group_members;
create trigger guard_group_member_identity before update on public.chat_group_members for each row execute function private.guard_group_member_identity();
drop trigger if exists guard_community_member_identity on public.community_members;
create trigger guard_community_member_identity before update on public.community_members for each row execute function private.guard_community_member_identity();
drop trigger if exists guard_group_message_identity on public.chat_group_messages;
create trigger guard_group_message_identity before update on public.chat_group_messages for each row execute function private.guard_group_message_identity();
drop trigger if exists guard_community_message_identity on public.community_messages;
create trigger guard_community_message_identity before update on public.community_messages for each row execute function private.guard_community_message_identity();
drop trigger if exists guard_group_owner_identity on public.chat_groups;
create trigger guard_group_owner_identity before update on public.chat_groups for each row execute function private.guard_group_owner_identity();
drop trigger if exists guard_community_owner_identity on public.communities;
create trigger guard_community_owner_identity before update on public.communities for each row execute function private.guard_community_owner_identity();

revoke all on function private.guard_group_member_identity(),private.guard_community_member_identity(),private.guard_group_message_identity(),private.guard_community_message_identity(),private.guard_group_owner_identity(),private.guard_community_owner_identity() from public,anon,authenticated;

drop policy if exists "group admins invite members" on public.chat_group_members;
create policy "group admins or permitted members invite" on public.chat_group_members
for insert to authenticated with check (
  user_id <> (select auth.uid())
  and role='member' and status='invited' and invited_by=(select auth.uid())
  and (
    private.is_chat_group_admin(group_id)
    or (
      private.is_chat_group_member(group_id)
      and exists(select 1 from public.chat_groups g where g.id=group_id and g.members_can_add)
    )
  )
);

drop policy if exists "moderators create channels" on public.community_channels;
create policy "moderators or permitted members create channels" on public.community_channels
for insert to authenticated with check (
  created_by=(select auth.uid())
  and (
    private.is_community_moderator(community_id)
    or (
      private.is_community_member(community_id)
      and exists(select 1 from public.communities c where c.id=community_id and c.members_can_create_channels)
    )
  )
);

do $$
declare t text;
begin
  foreach t in array array['chat_group_messages','chat_group_members','chat_group_message_reactions','community_messages','community_members','community_reports'] loop
    if not exists(select 1 from pg_publication_tables where pubname='supabase_realtime' and schemaname='public' and tablename=t) then
      execute format('alter publication supabase_realtime add table public.%I',t);
    end if;
  end loop;
end $$;
