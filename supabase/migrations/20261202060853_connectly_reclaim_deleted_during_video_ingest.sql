-- If a user deletes a post while the Cloudflare ingest request is in flight,
-- preserve the newly returned provider UID as a deletion job even though the
-- feed-video job row has already cascaded away.
create or replace function public.connectly_finish_feed_video_job(
  p_media_id uuid,p_status text,p_provider_asset_id text default null,p_error text default null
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
      insert into private.media_deletion_queue(provider,provider_asset_id,reason)
      values('cloudflare_stream',p_provider_asset_id,'video_ingest_completed_after_post_delete');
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
revoke all on function public.connectly_finish_feed_video_job(uuid,text,text,text) from public,anon,authenticated;
grant execute on function public.connectly_finish_feed_video_job(uuid,text,text,text) to service_role;
