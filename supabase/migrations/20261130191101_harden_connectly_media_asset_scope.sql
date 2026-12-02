alter table public.media_assets add constraint media_assets_bucket_id_check check(bucket_id='connectly-media');
alter table public.media_assets add constraint media_assets_storage_path_scope_check check(storage_path like scope_type || '/' || scope_id::text || '/' || owner_id::text || '/%');
