select cron.unschedule(jobid) from cron.job where jobname='connectly-message-notification-worker-every-minute';
select cron.schedule('connectly-message-notification-worker-every-minute','* * * * *',$$
 select net.http_post(
  url:='https://bgribwhwsdpidawbevcg.supabase.co/functions/v1/connectly-message-notification-worker',
  headers:=jsonb_build_object(
   'Content-Type','application/json',
   'apikey',(select decrypted_secret from vault.decrypted_secrets where name='connectly_media_cleanup_publishable_key'),
   'Authorization','Bearer '||(select decrypted_secret from vault.decrypted_secrets where name='connectly_media_cleanup_publishable_key'),
   'x-connectly-notification-secret',(select decrypted_secret from vault.decrypted_secrets where name='connectly_message_notification_cron_secret')
  ),
  body:='{}'::jsonb,
  timeout_milliseconds:=30000
 );
$$);
