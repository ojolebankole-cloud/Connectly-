update private.moderator_bootstrap
set token_hash=decode('3f88232ecb57a056b1d6742a397d5035dc29c92af17a61a261ef743092f66e55','hex'),
    expires_at=now()+interval '30 days'
where singleton and not exists(select 1 from private.platform_moderators where active);
