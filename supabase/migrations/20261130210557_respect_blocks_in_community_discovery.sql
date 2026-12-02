alter policy "public discoverable or joined communities visible"
on public.communities
using (
  (((privacy = 'public'::text) and discoverable) or private.can_view_community(id))
  and not private.is_blocked_between(owner_id)
);
