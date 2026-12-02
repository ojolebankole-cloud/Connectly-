drop function if exists public.connectly_my_moderation_actions();
create function public.connectly_my_moderation_actions()
returns table(id uuid,action text,reason text,report_type text,created_at timestamptz,appeal_status text,appeal_decision text,appeal_decision_reason text,appeal_reviewed_at timestamptz)
language sql stable security definer set search_path=''
as $$ select a.id,a.action,a.reason,a.report_type,a.created_at,ap.status,ap.decision,ap.decision_reason,ap.reviewed_at from public.moderation_actions a left join public.moderation_appeals ap on ap.moderation_action_id=a.id where a.target_user_id=(select auth.uid()) and a.action in ('warned','content_removed','user_suspended','user_banned') order by a.created_at desc limit 100; $$;
revoke all on function public.connectly_my_moderation_actions() from public,anon;
grant execute on function public.connectly_my_moderation_actions() to authenticated;
