alter table public.conversations drop constraint if exists conversations_canonical_pair;
create unique index if not exists conversations_unique_unordered_pair on public.conversations(least(user_a,user_b),greatest(user_a,user_b));
drop function if exists public.open_direct_conversation(uuid);
create function public.open_direct_conversation(p_other uuid) returns uuid
language plpgsql security invoker set search_path='' as $$
declare me uuid := auth.uid(); cid uuid;
begin
 if me is null or p_other is null or p_other=me then raise exception 'Invalid conversation participants'; end if;
 if exists(select 1 from public.user_blocks x where (x.blocker_id=me and x.blocked_id=p_other) or (x.blocker_id=p_other and x.blocked_id=me)) then raise exception 'Messaging is unavailable for this user'; end if;
 select id into cid from public.conversations where (user_a=me and user_b=p_other) or (user_a=p_other and user_b=me) limit 1;
 if cid is null then insert into public.conversations(user_a,user_b) values(me,p_other) returning id into cid; insert into public.conversation_members(conversation_id,user_id) values(cid,me),(cid,p_other) on conflict do nothing; end if;
 return cid;
end; $$;
revoke all on function public.open_direct_conversation(uuid) from public,anon;
grant execute on function public.open_direct_conversation(uuid) to authenticated;
