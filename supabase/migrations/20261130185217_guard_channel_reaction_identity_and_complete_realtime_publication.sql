
-- Prevent channel and reaction rows from being reassigned across resources.
create or replace function private.guard_community_channel_identity()
returns trigger language plpgsql security invoker set search_path=''
as $$ begin
  if new.id is distinct from old.id or new.community_id is distinct from old.community_id or new.created_by is distinct from old.created_by or new.created_at is distinct from old.created_at then
    raise exception 'Community channel identity fields cannot be changed';
  end if;
  return new;
end $$;
create or replace function private.guard_group_reaction_identity()
returns trigger language plpgsql security invoker set search_path=''
as $$ begin
  if new.message_id is distinct from old.message_id or new.user_id is distinct from old.user_id or new.created_at is distinct from old.created_at then
    raise exception 'Group reaction identity fields cannot be changed';
  end if;
  return new;
end $$;
drop trigger if exists guard_community_channel_identity on public.community_channels;
create trigger guard_community_channel_identity before update on public.community_channels for each row execute function private.guard_community_channel_identity();
drop trigger if exists guard_group_reaction_identity on public.chat_group_message_reactions;
create trigger guard_group_reaction_identity before update on public.chat_group_message_reactions for each row execute function private.guard_group_reaction_identity();
revoke all on function private.guard_community_channel_identity(),private.guard_group_reaction_identity() from public,anon,authenticated;

do $$
declare t text;
begin
  foreach t in array array['chat_groups','community_channels','communities'] loop
    if not exists(select 1 from pg_publication_tables where pubname='supabase_realtime' and schemaname='public' and tablename=t) then
      execute format('alter publication supabase_realtime add table public.%I',t);
    end if;
  end loop;
end $$;
