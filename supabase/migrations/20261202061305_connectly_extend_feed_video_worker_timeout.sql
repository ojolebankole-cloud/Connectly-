select cron.unschedule(jobid) from cron.job where jobname='connectly-feed-video-worker-every-5-minutes';
select cron.schedule('connectly-feed-video-worker-every-5-minutes','*/5 * * * *',$$
  select net.http_post(
    url:='https://bgribwhwsdpidawbevcg.supabase.co/functions/v1/connectly-feed-video-worker',
    headers:=jsonb_build_object('Content-Type','application/json','x-connectly-cron-secret',(select decrypted_secret from vault.decrypted_secrets where name='connectly_media_cleanup_cron_secret')),
    body:='{}'::jsonb,
    timeout_milliseconds:=120000
  );
$$);
