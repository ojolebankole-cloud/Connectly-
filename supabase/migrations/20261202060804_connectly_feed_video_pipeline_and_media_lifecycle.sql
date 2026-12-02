-- Feed video metadata, adaptive-stream processing queue, and durable media deletion.
alter table public.post_media
  add column if not exists thumbnail_path text,
  add column if not exists transcode_status text not null default 'not_required',
  add column if not exists playback_provider text,
  add column if not exists provider_asset_id text;

alter table public.post_media
  drop constraint if exists post_media_transcode_status_check;
alter table public.post_media
  add constraint post_media_transcode_status_check
  check (transcode_status in ('not_required','queued','processing','ready','failed'));
alter table public.post_media
  drop constraint if exists post_media_playback_provider_check;
alter table public.post_media
  add constraint post_media_playback_provider_check
  check (playback_provider is null or playback_provider in ('cloudflare_stream'));

create index if not exists post_media_video_status_idx
  on public.post_media(transcode_status, created_at desc)
  where media_type='video';
create index if not exists post_media_provider_asset_idx
  on public.post_media(provider_asset_id)
  where provider_asset_id is not null;

create table if not exists private.feed_video_transcode_jobs (
  media_id uuid primary key references public.post_media(id) on delete cascade,
  status text not null default 'pending' check (status in ('pending','processing','ready','failed')),
  provider_asset_id text,
  attempts integer not null default 0 check (attempts between 0 and 20),
  claimed_at timestamptz,
  next_attempt_at timestamptz not null default now(),
  last_error text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
create index if not exists feed_video_transcode_due_idx
  on private.feed_video_transcode_jobs(status,next_attempt_at,created_at);
alter table private.feed_video_transcode_jobs enable row level security;
revoke all on private.feed_video_transcode_jobs from public,anon,authenticated;

create table if not exists private.media_deletion_queue (
  id bigint generated always as identity primary key,
  bucket_id text,
  object_path text,
  provider text,
  provider_asset_id text,
  reason text not null default 'content_deleted',
  status text not null default 'pending' check (status in ('pending','processing','failed')),
  attempts integer not null default 0 check (attempts between 0 and 30),
  next_attempt_at timestamptz not null default now(),
  claimed_at timestamptz,
  last_error text,
  requested_at timestamptz not null default now(),
  constraint media_deletion_target_check check (
    (bucket_id is not null and object_path is not null)
    or (provider is not null and provider_asset_id is not null)
  )
);
create index if not exists media_deletion_due_idx
  on private.media_deletion_queue(status,next_attempt_at,requested_at);
alter table private.media_deletion_queue enable row level security;
revoke all on private.media_deletion_queue from public,anon,authenticated;

create or replace function private.enqueue_feed_video_transcode_job()
returns trigger language plpgsql security definer set search_path=''
as $$
begin
  if new.media_type='video' then
    insert into private.feed_video_transcode_jobs(media_id,status)
    values(new.id,'pending') on conflict(media_id) do nothing;
  end if;
  return new;
end;
$$;
revoke all on function private.enqueue_feed_video_transcode_job() from public,anon,authenticated;
drop trigger if exists enqueue_feed_video_transcode_job on public.post_media;
create trigger enqueue_feed_video_transcode_job
  after insert on public.post_media
  for each row when (new.media_type='video')
  execute function private.enqueue_feed_video_transcode_job();

-- Queue both the source and poster before the relational row disappears.
-- Cloudflare assets are independently queued so account/post deletion can
-- clean up provider-side renditions as well as Supabase Storage objects.
create or replace function private.queue_deleted_feed_media()
returns trigger language plpgsql security definer set search_path=''
as $$
begin
  insert into private.media_deletion_queue(bucket_id,object_path,reason)
  values('feed-media',old.storage_path,'feed_post_media_deleted');
  if old.thumbnail_path is not null then
    insert into private.media_deletion_queue(bucket_id,object_path,reason)
    values('feed-media',old.thumbnail_path,'feed_video_poster_deleted');
  end if;
  if old.provider_asset_id is not null and old.playback_provider='cloudflare_stream' then
    insert into private.media_deletion_queue(provider,provider_asset_id,reason)
    values('cloudflare_stream',old.provider_asset_id,'feed_video_asset_deleted');
  end if;
  return old;
end;
$$;
revoke all on function private.queue_deleted_feed_media() from public,anon,authenticated;
drop trigger if exists queue_deleted_feed_media on public.post_media;
create trigger queue_deleted_feed_media
  after delete on public.post_media
  for each row execute function private.queue_deleted_feed_media();

-- Backfill existing video rows into the same adaptive-stream processing path.
update public.post_media set transcode_status='queued'
where media_type='video' and transcode_status='not_required';
insert into private.feed_video_transcode_jobs(media_id,status)
select id,'pending' from public.post_media
where media_type='video'
on conflict(media_id) do nothing;

create or replace function private.connectly_delete_post(p_post_id uuid)
returns void language plpgsql security definer set search_path=''
as $$
declare v_author uuid; v_uid uuid := (select auth.uid());
begin
  if v_uid is null then raise exception 'Sign in to delete this post.' using errcode='28000'; end if;
  select author_id into v_author from public.posts where id=p_post_id for update;
  if v_author is null then return; end if;
  if v_author is distinct from v_uid then raise exception 'You can only delete your own post.' using errcode='42501'; end if;
  -- Post children (comments, reactions, saved rows and media metadata) cascade.
  -- Reposts are intentionally retained with shared_post_id set to NULL.
  delete from public.posts where id=p_post_id;
end;
$$;
revoke all on function private.connectly_delete_post(uuid) from public,anon;
grant execute on function private.connectly_delete_post(uuid) to authenticated;
create or replace function public.connectly_delete_post(p_post_id uuid)
returns void language sql security invoker set search_path=''
as $$ select private.connectly_delete_post(p_post_id); $$;
revoke all on function public.connectly_delete_post(uuid) from public,anon;
grant execute on function public.connectly_delete_post(uuid) to authenticated;

create or replace function public.connectly_claim_feed_video_jobs(p_limit integer default 1)
returns table(media_id uuid,post_id uuid,owner_id uuid,storage_path text,mime_type text,file_size_bytes bigint,provider_asset_id text,attempts integer)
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
  select m.id,m.post_id,p.author_id,m.storage_path,m.mime_type,m.file_size_bytes,
         claimed.provider_asset_id,claimed.attempts
  from claimed join public.post_media m on m.id=claimed.media_id
  join public.posts p on p.id=m.post_id;
end;
$$;
revoke all on function public.connectly_claim_feed_video_jobs(integer) from public,anon,authenticated;
grant execute on function public.connectly_claim_feed_video_jobs(integer) to service_role;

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
  if not found then return; end if;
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

create or replace function public.connectly_claim_media_deletion_jobs(p_limit integer default 100,p_include_provider_assets boolean default false)
returns table(id bigint,bucket_id text,object_path text,provider text,provider_asset_id text)
language plpgsql security definer set search_path=''
as $$
begin
  if coalesce((select auth.jwt()->>'role'),'')<>'service_role' then raise exception 'Service role required' using errcode='42501'; end if;
  if p_limit<1 or p_limit>500 then raise exception 'Batch must be between 1 and 500.' using errcode='22023'; end if;
  return query
  with due as (
    select q.id from private.media_deletion_queue q
    where ((q.status='pending' and q.next_attempt_at<=now()) or (q.status='processing' and q.claimed_at<now()-interval '15 minutes'))
      and (q.provider_asset_id is null or p_include_provider_assets)
    order by q.requested_at for update skip locked limit p_limit
  )
  update private.media_deletion_queue q
  set status='processing',claimed_at=now()
  from due where q.id=due.id
  returning q.id,q.bucket_id,q.object_path,q.provider,q.provider_asset_id;
end;
$$;
revoke all on function public.connectly_claim_media_deletion_jobs(integer,boolean) from public,anon,authenticated;
grant execute on function public.connectly_claim_media_deletion_jobs(integer,boolean) to service_role;

create or replace function public.connectly_finish_media_deletion_job(p_id bigint,p_success boolean,p_error text default null)
returns void language plpgsql security definer set search_path=''
as $$
begin
  if coalesce((select auth.jwt()->>'role'),'')<>'service_role' then raise exception 'Service role required' using errcode='42501'; end if;
  if p_success then
    delete from private.media_deletion_queue where id=p_id;
  else
    update private.media_deletion_queue
    set attempts=attempts+1,
        status=case when attempts+1>=12 then 'failed' else 'pending' end,
        next_attempt_at=now()+make_interval(mins=>least(360,power(2,least(attempts+1,8))::integer)),
        claimed_at=null,last_error=left(coalesce(p_error,'Storage/provider deletion failed.'),1000)
    where id=p_id;
  end if;
end;
$$;
revoke all on function public.connectly_finish_media_deletion_job(bigint,boolean,text) from public,anon,authenticated;
grant execute on function public.connectly_finish_media_deletion_job(bigint,boolean,text) to service_role;

-- Storage objects must be deleted through the Storage API, not SQL. The
-- candidate scan therefore only returns unreferenced object names to the
-- service-role Edge Function. Poster paths count as live feed references.
create or replace function public.connectly_claim_media_cleanup_candidates(p_limit integer default 200)
returns table(bucket_id text,name text)
language plpgsql security definer set search_path=''
as $$
declare v_last timestamptz;
begin
  if coalesce((select auth.jwt()->>'role'),'')<>'service_role' then raise exception 'Service role required' using errcode='42501'; end if;
  if p_limit<1 or p_limit>500 then raise exception 'Cleanup batch must be 1–500.' using errcode='22023'; end if;
  perform pg_advisory_xact_lock(hashtext('connectly_media_cleanup'));
  select last_started_at into v_last from private.media_cleanup_control where singleton for update;
  if v_last>now()-interval '10 minutes' then return; end if;
  update private.media_cleanup_control set last_started_at=now() where singleton;
  delete from public.stories s where s.expires_at<=now() and (not s.archive_enabled or s.expires_at<=now()-interval '365 days');
  delete from public.media_assets a where a.created_at<now()-interval '2 hours'
    and not exists(select 1 from public.messages m where m.media_path=a.storage_path)
    and not exists(select 1 from public.chat_group_messages m where m.media_path=a.storage_path)
    and not exists(select 1 from public.community_messages m where m.media_path=a.storage_path);
  return query
  select o.bucket_id,o.name from storage.objects o
  where o.bucket_id in ('profile-media','feed-media','stories-media','moments-media','group-media','community-media','connectly-media','connectly-documents')
    and o.created_at<now()-interval '2 hours'
    and case o.bucket_id
      when 'profile-media' then not (exists(select 1 from public.profiles p where p.avatar_path=o.name or p.cover_path=o.name) or exists(select 1 from public.chat_groups g where g.avatar_path=o.name) or exists(select 1 from public.communities c where c.avatar_path=o.name))
      when 'feed-media' then not exists(select 1 from public.post_media p where p.storage_path=o.name or p.thumbnail_path=o.name)
      when 'stories-media' then not exists(select 1 from public.story_media s where s.storage_path=o.name)
      when 'moments-media' then not exists(select 1 from public.moments m where m.storage_path=o.name)
      when 'group-media' then not exists(select 1 from public.chat_group_messages m where m.media_path=o.name)
      when 'community-media' then not exists(select 1 from public.community_messages m where m.media_path=o.name)
      when 'connectly-media' then not (exists(select 1 from public.media_assets a where a.storage_path=o.name) or exists(select 1 from public.messages m where m.media_path=o.name) or exists(select 1 from public.chat_group_messages m where m.media_path=o.name) or exists(select 1 from public.community_messages m where m.media_path=o.name))
      when 'connectly-documents' then not exists(select 1 from public.journal_attachments j where j.storage_path=o.name)
      else false end
  order by o.created_at asc limit p_limit;
end;
$$;
revoke all on function public.connectly_claim_media_cleanup_candidates(integer) from public,anon,authenticated;
grant execute on function public.connectly_claim_media_cleanup_candidates(integer) to service_role;

select cron.unschedule(jobid) from cron.job where jobname='connectly-feed-video-worker-every-5-minutes';
select cron.schedule('connectly-feed-video-worker-every-5-minutes','*/5 * * * *',$$
  select net.http_post(
    url:='https://bgribwhwsdpidawbevcg.supabase.co/functions/v1/connectly-feed-video-worker',
    headers:=jsonb_build_object('Content-Type','application/json','x-connectly-cron-secret',(select decrypted_secret from vault.decrypted_secrets where name='connectly_media_cleanup_cron_secret')),
    body:='{}'::jsonb,
    timeout_milliseconds:=30000
  );
$$);
