create or replace function public.prepare_story_insert()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if new.author_id is distinct from (select auth.uid()) then
    raise exception 'A story must be created by its signed-in author.' using errcode = '42501';
  end if;
  new.created_at := now();
  new.expires_at := new.created_at + interval '24 hours';
  new.archive_enabled := coalesce(
    (select p.story_archive_enabled from public.profiles p where p.id = (select auth.uid())),
    true
  );
  return new;
end;
$$;
revoke all on function public.prepare_story_insert() from public, anon, authenticated;
drop trigger if exists prepare_story_insert on public.stories;
create trigger prepare_story_insert
before insert on public.stories
for each row execute function public.prepare_story_insert();
