alter table private.media_deletion_queue add column if not exists requested_by uuid;
create or replace function private.queue_deleted_feed_media()
returns trigger language plpgsql security definer set search_path=''
as $$
begin
  insert into private.media_deletion_queue(bucket_id,object_path,reason,requested_by)
  values('feed-media',old.storage_path,'feed_post_media_deleted',auth.uid());
  if old.thumbnail_path is not null then
    insert into private.media_deletion_queue(bucket_id,object_path,reason,requested_by)
    values('feed-media',old.thumbnail_path,'feed_video_poster_deleted',auth.uid());
  end if;
  if old.provider_asset_id is not null and old.playback_provider='cloudflare_stream' then
    insert into private.media_deletion_queue(provider,provider_asset_id,reason,requested_by)
    values('cloudflare_stream',old.provider_asset_id,'feed_video_asset_deleted',auth.uid());
  end if;
  return old;
end;
$$;
revoke all on function private.queue_deleted_feed_media() from public,anon,authenticated;

drop function if exists public.connectly_finish_feed_video_job(uuid,text,text,text);
create function public.connectly_finish_feed_video_job(
  p_media_id uuid,p_status text,p_provider_asset_id text default null,p_error text default null,p_owner_id uuid default null
)
returns void language plpgsql security definer set search_path=''
as $$
declare v_attempts integer; v_job_status text;
begin
  if coalesce((select auth.jwt()->>'role'),'')<>'service_role' then raise exception 'Service role required' using errcode='42501'; end if;
  if p_status not in ('processing','ready','failed') then raise exception 'Invalid video processing state.' using errcode='22023'; end if;
  select attempts into v_attempts from private.feed_video_transcode_jobs where media_id=p_media_id for update;
  if not found then
    if p_provider_asset_id is not null then
      insert into private.media_deletion_queue(provider,provider_asset_id,reason,requested_by)
      values('cloudflare_stream',p_provider_asset_id,'video_ingest_completed_after_post_delete',p_owner_id);
    end if;
    return;
  end if;
  if p_status='ready' then
    update private.feed_video_transcode_jobs set status='ready',provider_asset_id=coalesce(p_provider_asset_id,provider_asset_id),claimed_at=null,last_error=null,updated_at=now() where media_id=p_media_id;
    update public.post_media set transcode_status='ready',playback_provider='cloudflare_stream',provider_asset_id=coalesce(p_provider_asset_id,provider_asset_id) where id=p_media_id;
  elsif p_status='processing' then
    update private.feed_video_transcode_jobs set status='pending',provider_asset_id=coalesce(p_provider_asset_id,provider_asset_id),claimed_at=null,next_attempt_at=now()+interval '5 minutes',last_error=null,updated_at=now() where media_id=p_media_id;
    update public.post_media set transcode_status='processing',playback_provider=case when coalesce(p_provider_asset_id,provider_asset_id) is not null then 'cloudflare_stream' else playback_provider end,provider_asset_id=coalesce(p_provider_asset_id,provider_asset_id) where id=p_media_id;
  else
    v_attempts:=coalesce(v_attempts,0)+1;
    v_job_status:=case when v_attempts>=8 then 'failed' else 'pending' end;
    update private.feed_video_transcode_jobs set status=v_job_status,attempts=v_attempts,claimed_at=null,next_attempt_at=now()+make_interval(mins=>least(60,power(2,least(v_attempts,6))::integer)),last_error=left(coalesce(p_error,'Video processing failed.'),1000),updated_at=now() where media_id=p_media_id;
    update public.post_media set transcode_status=case when v_job_status='failed' then 'failed' else 'queued' end,provider_asset_id=coalesce(p_provider_asset_id,provider_asset_id) where id=p_media_id;
  end if;
end;
$$;
revoke all on function public.connectly_finish_feed_video_job(uuid,text,text,text,uuid) from public,anon,authenticated;
grant execute on function public.connectly_finish_feed_video_job(uuid,text,text,text,uuid) to service_role;

create or replace function public.connectly_list_account_video_assets(p_user_id uuid)
returns table(provider_asset_id text)
language plpgsql security definer set search_path=''
as $$
begin
  if coalesce((select auth.jwt()->>'role'),'')<>'service_role' then raise exception 'Service role required' using errcode='42501'; end if;
  return query
    select distinct m.provider_asset_id from public.post_media m
    join public.posts p on p.id=m.post_id
    where p.author_id=p_user_id and m.provider_asset_id is not null
    union
    select distinct q.provider_asset_id from private.media_deletion_queue q
    where q.requested_by=p_user_id and q.provider='cloudflare_stream' and q.provider_asset_id is not null;
end;
$$;
revoke all on function public.connectly_list_account_video_assets(uuid) from public,anon,authenticated;
grant execute on function public.connectly_list_account_video_assets(uuid) to service_role;
