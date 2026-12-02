revoke all on table
  public.discovery_settings,
  public.search_history,
  public.creator_recommendation_feedback,
  public.post_hashtags
from public, anon;

grant select, insert, update on public.discovery_settings to authenticated;
grant select, insert, delete on public.search_history to authenticated;
grant select, insert, update, delete on public.creator_recommendation_feedback to authenticated;
grant select, insert, delete on public.post_hashtags to authenticated;
