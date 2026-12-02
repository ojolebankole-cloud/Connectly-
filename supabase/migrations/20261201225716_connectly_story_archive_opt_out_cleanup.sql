create or replace function private.sync_story_archive_preference()
returns trigger language plpgsql security definer set search_path=''
as $$ begin
 if old.story_archive_enabled is distinct from new.story_archive_enabled and new.story_archive_enabled=false then
  update public.stories set archive_enabled=false where author_id=new.id and archive_enabled=true;
 end if;
 return new;
end; $$;
revoke all on function private.sync_story_archive_preference() from public,anon,authenticated;
drop trigger if exists connectly_sync_story_archive_preference on public.profiles;
create trigger connectly_sync_story_archive_preference after update of story_archive_enabled on public.profiles for each row execute function private.sync_story_archive_preference();
