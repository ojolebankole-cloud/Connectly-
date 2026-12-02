select vault.create_secret(encode(extensions.gen_random_bytes(32),'hex'),'connectly_owner_bootstrap_token','Single-use first platform owner claim token; do not expose in app config');
update private.moderator_bootstrap
set token_hash=extensions.digest(convert_to((select decrypted_secret from vault.decrypted_secrets where name='connectly_owner_bootstrap_token'),'UTF8'),'sha256'),
    expires_at=now()+interval '30 days'
where singleton and not exists(select 1 from private.platform_moderators where active);
