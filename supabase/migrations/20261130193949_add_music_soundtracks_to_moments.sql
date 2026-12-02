alter table public.moments add column if not exists soundtrack jsonb;
alter table public.moments drop constraint if exists moments_soundtrack_shape_check;
alter table public.moments add constraint moments_soundtrack_shape_check check (
  soundtrack is null or (
    jsonb_typeof(soundtrack)='object'
    and soundtrack ? 'title'
    and soundtrack ? 'artist'
    and jsonb_typeof(soundtrack->'title')='string'
    and jsonb_typeof(soundtrack->'artist')='string'
    and length(soundtrack->>'title') between 1 and 200
    and length(soundtrack->>'artist') between 1 and 200
    and (not (soundtrack ? 'preview_url') or soundtrack->>'preview_url' like 'https://%')
    and (not (soundtrack ? 'store_url') or soundtrack->>'store_url' like 'https://%')
  )
);
