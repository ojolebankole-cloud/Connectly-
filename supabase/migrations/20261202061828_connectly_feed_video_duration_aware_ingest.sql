drop function if exists public.connectly_claim_feed_video_jobs(integer);
create function public.connectly_claim_feed_video_jobs(p_limit integer default 1)
returns table(
  media_id uuid,post_id uuid,owner_id uuid,storage_path text,mime_type text,
  file_size_bytes bigint,duration_ms integer,provider_asset_id text,attempts integer
)
language plpgsql security definer set search_path=''
as $$
begin
  if coalesce((select auth.jwt()->>'role'),'')<>'service_role' then raise exception 'Service role required' using errcode='42501'; end if;
  if p_limit<1 or p_limit>5 then raise exception 'Batch must be between 1 and 5.' using errcode='22023'; end if;
  return query
  with due as (
    select j.media_id from private.feed_video_transcode_jobs j
    where (j.status='pending' and j.next_attempt_at<=now())
       or (j.status='processing' and j.claimed_at<now()-interval '15 minutes')
    order by j.next_attempt_at,j.created_at
    for update skip locked limit p_limit
  ), claimed as (
    update private.feed_video_transcode_jobs j
    set status='processing',claimed_at=now(),updated_at=now()
    from due where j.media_id=due.media_id
    returning j.media_id,j.provider_asset_id,j.attempts
  )
  select m.id,m.post_id,p.author_id,m.storage_path,m.mime_type,m.file_size_bytes,m.duration_ms,
         claimed.provider_asset_id,claimed.attempts
  from claimed join public.post_media m on m.id=claimed.media_id
  join public.posts p on p.id=m.post_id;
end;
$$;
revoke all on function public.connectly_claim_feed_video_jobs(integer) from public,anon,authenticated;
grant execute on function public.connectly_claim_feed_video_jobs(integer) to service_role;
