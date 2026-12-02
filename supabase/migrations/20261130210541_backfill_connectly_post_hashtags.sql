insert into public.post_hashtags(post_id, tag)
select p.id, lower(matches.match[2])
from public.posts p
cross join lateral regexp_matches(
  coalesce(p.body, ''),
  '(^|[^A-Za-z0-9_])#([A-Za-z0-9_]{1,40})',
  'g'
) as matches(match)
on conflict (post_id, tag) do nothing;
