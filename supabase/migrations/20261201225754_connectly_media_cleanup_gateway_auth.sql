select vault.create_secret('sb_publishable_wigiz8el262e0GeVQCtuDQ_yyS5kSLf','connectly_media_cleanup_publishable_key','Public Connectly key for scheduled Edge Function gateway calls');
select cron.unschedule(jobid) from cron.job where jobname='connectly-media-cleanup-every-15-minutes';
select cron.schedule('connectly-media-cleanup-every-15-minutes','*/15 * * * *',$$
 select net.http_post(url:='https://bgribwhwsdpidawbevcg.supabase.co/functions/v1/connectly-media-cleanup',
  headers:=jsonb_build_object('Content-Type','application/json','apikey',(select decrypted_secret from vault.decrypted_secrets where name='connectly_media_cleanup_publishable_key'),'Authorization','Bearer '||(select decrypted_secret from vault.decrypted_secrets where name='connectly_media_cleanup_publishable_key'),'x-connectly-cron-secret',(select decrypted_secret from vault.decrypted_secrets where name='connectly_media_cleanup_cron_secret')),
  body:='{}'::jsonb,timeout_milliseconds:=30000);
$$);
