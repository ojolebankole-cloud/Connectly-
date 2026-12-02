select vault.create_secret(encode(extensions.gen_random_bytes(32),'hex'),'connectly_message_notification_cron_secret','Internal authentication for scheduled Connectly message notification worker');
