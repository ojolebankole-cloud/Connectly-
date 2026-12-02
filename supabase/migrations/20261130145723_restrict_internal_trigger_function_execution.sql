-- These are trigger-only functions, not client-callable RPC endpoints.
revoke all on function public.rls_auto_enable() from public, anon, authenticated;
revoke all on function public.set_profile_updated_at() from public, anon, authenticated;
