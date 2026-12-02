alter policy search_history_read_own
on public.search_history
using (
  user_id = (select auth.uid())
  and coalesce((
    select ds.search_history_enabled
    from public.discovery_settings ds
    where ds.user_id = (select auth.uid())
  ), true)
);
