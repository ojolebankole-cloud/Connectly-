create table if not exists private.media_cleanup_control(singleton boolean primary key default true check(singleton),last_started_at timestamptz not null default '-infinity');
insert into private.media_cleanup_control(singleton) values(true) on conflict(singleton) do nothing;
alter table private.media_cleanup_control enable row level security;
revoke all on private.media_cleanup_control from public,anon,authenticated;

create function public.connectly_claim_media_cleanup_candidates(p_limit integer default 200)
returns table(bucket_id text,name text) language plpgsql security definer set search_path=''
as $$
declare v_last timestamptz;
begin
 if coalesce((select auth.jwt()->>'role'),'')<>'service_role' then raise exception 'Service role required' using errcode='42501'; end if;
 if p_limit<1 or p_limit>500 then raise exception 'Cleanup batch must be 1–500.' using errcode='22023'; end if;
 perform pg_advisory_xact_lock(hashtext('connectly_media_cleanup'));
 select last_started_at into v_last from private.media_cleanup_control where singleton for update;
 if v_last>now()-interval '10 minutes' then return; end if;
 update private.media_cleanup_control set last_started_at=now() where singleton;
 delete from public.stories s where s.expires_at<=now() and not s.archive_enabled;
 delete from public.media_assets a where a.created_at<now()-interval '2 hours'
  and not exists(select 1 from public.messages m where m.media_path=a.storage_path)
  and not exists(select 1 from public.chat_group_messages m where m.media_path=a.storage_path)
  and not exists(select 1 from public.community_messages m where m.media_path=a.storage_path);
 return query select o.bucket_id,o.name from storage.objects o
 where o.bucket_id in ('profile-media','feed-media','stories-media','moments-media','group-media','community-media','connectly-media','connectly-documents')
 and o.created_at<now()-interval '2 hours'
 and case o.bucket_id
  when 'profile-media' then not (exists(select 1 from public.profiles p where p.avatar_path=o.name or p.cover_path=o.name) or exists(select 1 from public.chat_groups g where g.avatar_path=o.name) or exists(select 1 from public.communities c where c.avatar_path=o.name))
  when 'feed-media' then not exists(select 1 from public.post_media p where p.storage_path=o.name)
  when 'stories-media' then not exists(select 1 from public.story_media s where s.storage_path=o.name)
  when 'moments-media' then not exists(select 1 from public.moments m where m.storage_path=o.name)
  when 'group-media' then not exists(select 1 from public.chat_group_messages m where m.media_path=o.name)
  when 'community-media' then not exists(select 1 from public.community_messages m where m.media_path=o.name)
  when 'connectly-media' then not (exists(select 1 from public.media_assets a where a.storage_path=o.name) or exists(select 1 from public.messages m where m.media_path=o.name) or exists(select 1 from public.chat_group_messages m where m.media_path=o.name) or exists(select 1 from public.community_messages m where m.media_path=o.name))
  when 'connectly-documents' then not exists(select 1 from public.journal_attachments j where j.storage_path=o.name)
  else false end
 order by o.created_at asc limit p_limit;
end; $$;
revoke all on function public.connectly_claim_media_cleanup_candidates(integer) from public,anon,authenticated;
grant execute on function public.connectly_claim_media_cleanup_candidates(integer) to service_role;

select vault.create_secret(encode(extensions.gen_random_bytes(48),'hex'),'connectly_media_cleanup_cron_secret','Connectly media cleanup scheduler authentication');
create function public.connectly_verify_media_cleanup_secret(p_secret text)
returns boolean language sql security definer set search_path=''
as $$ select coalesce(p_secret,'')<>'' and exists(select 1 from vault.decrypted_secrets where name='connectly_media_cleanup_cron_secret' and secret=p_secret); $$;
revoke all on function public.connectly_verify_media_cleanup_secret(text) from public;
grant execute on function public.connectly_verify_media_cleanup_secret(text) to anon;
select cron.unschedule(jobid) from cron.job where jobname='connectly-media-cleanup-every-15-minutes';
select cron.schedule('connectly-media-cleanup-every-15-minutes','*/15 * * * *',$$
 select net.http_post(url:='https://bgribwhwsdpidawbevcg.supabase.co/functions/v1/connectly-media-cleanup',
  headers:=jsonb_build_object('Content-Type','application/json','x-connectly-cron-secret',(select decrypted_secret from vault.decrypted_secrets where name='connectly_media_cleanup_cron_secret')),
  body:='{}'::jsonb);
$$);
