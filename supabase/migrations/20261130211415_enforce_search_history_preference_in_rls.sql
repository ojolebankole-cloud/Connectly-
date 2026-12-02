alter policy search_history_insert_own
on public.search_history
with check (
  user_id = (select auth.uid())
  and coalesce((
    select ds.search_history_enabled
    from public.discovery_settings ds
    where ds.user_id = (select auth.uid())
  ), true)
);
