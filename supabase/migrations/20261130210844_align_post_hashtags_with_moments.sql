alter table public.post_hashtags
  drop constraint post_hashtags_tag_check;
alter table public.post_hashtags
  add constraint post_hashtags_tag_check check (tag ~ '^[a-z0-9_]{1,40}$');

create or replace function public.sync_post_hashtags()
returns trigger
language plpgsql
security invoker
set search_path = public, pg_catalog
as $$
begin
  delete from public.post_hashtags where post_id = new.id;
  insert into public.post_hashtags(post_id, tag)
  select new.id, lower(matches.match[2])
  from regexp_matches(
    coalesce(new.body, ''),
    '(^|[^A-Za-z0-9_])#([A-Za-z0-9_]{1,40})',
    'g'
  ) as matches(match)
  on conflict (post_id, tag) do nothing;
  return new;
end;
$$;
revoke all on function public.sync_post_hashtags() from public, anon, authenticated;

insert into public.post_hashtags(post_id, tag)
select p.id, lower(matches.match[2])
from public.posts p
cross join lateral regexp_matches(
  coalesce(p.body, ''),
  '(^|[^A-Za-z0-9_])#([A-Za-z0-9_]{1,40})',
  'g'
) as matches(match)
on conflict (post_id, tag) do nothing;
