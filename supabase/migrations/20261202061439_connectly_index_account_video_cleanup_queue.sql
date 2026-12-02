create index if not exists media_deletion_requested_by_provider_idx
on private.media_deletion_queue(requested_by,provider)
where provider_asset_id is not null;
