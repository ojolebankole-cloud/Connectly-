-- Connectly conventional secure messaging: Signal/E2EE is intentionally removed.
-- Preflight confirmed no non-standard conversations/groups and no encrypted message envelopes.
do $$
begin
  if exists (select 1 from public.conversations where encryption_mode <> 'standard')
     or exists (select 1 from public.chat_groups where encryption_mode <> 'standard')
     or exists (select 1 from public.messages where encryption_version is not null or encrypted_payload is not null or sender_device_id is not null)
     or exists (select 1 from public.chat_group_messages where encryption_version is not null or encrypted_payload is not null or sender_device_id is not null) then
    raise exception 'Connectly security migration stopped: non-standard or encrypted message rows exist. Export/reconcile those records before removing Signal schema.';
  end if;
end $$;

-- Remove the dormant Signal activation/message guards and protocol RPCs.
drop trigger if exists connectly_guard_direct_e2ee_activation on public.conversations;
drop trigger if exists connectly_guard_group_e2ee_activation on public.chat_groups;
drop trigger if exists connectly_require_e2ee_direct_message on public.messages;
drop trigger if exists connectly_require_e2ee_group_message on public.chat_group_messages;

drop function if exists private.guard_e2ee_mode_activation();
drop function if exists private.enforce_direct_message_encryption_mode();
drop function if exists private.enforce_group_message_encryption_mode();
drop function if exists public.connectly_claim_e2ee_bundle(uuid, integer);
drop function if exists private.claim_e2ee_bundle(uuid, integer);

-- No Signal-mode conversation state or envelope columns remain in the standard client.
drop table if exists public.e2ee_group_key_envelopes cascade;
drop table if exists public.e2ee_devices cascade;
alter table public.conversations drop column if exists encryption_mode;
alter table public.chat_groups drop column if exists encryption_mode;
alter table public.messages
  drop column if exists encrypted_payload,
  drop column if exists encryption_version,
  drop column if exists sender_device_id;
alter table public.chat_group_messages
  drop column if exists encrypted_payload,
  drop column if exists encryption_version,
  drop column if exists sender_device_id;

-- All user-generated content buckets are private. Profile media remains intentionally
-- public identity artwork; all conversation, group, community, story, moment,
-- feed and journal media is private and subject to Storage RLS.
update storage.buckets
set public = false
where id in (
  'connectly-documents','connectly-media','feed-media','group-media',
  'community-media','moments-media','stories-media'
);

-- Correct the connectly-media group/community upload checks. The prior policy
-- accidentally referenced storage.foldername(g.name/c.name) instead of the object name.
drop policy if exists "connectly media members upload own folder" on storage.objects;
create policy "connectly media members upload own folder"
on storage.objects for insert to authenticated
with check (
  bucket_id = 'connectly-media'
  and (storage.foldername(name))[3] = (select auth.uid())::text
  and (
    (
      (storage.foldername(name))[1] = 'conversation'
      and exists (
        select 1 from public.conversation_members m
        where m.conversation_id = ((storage.foldername(name))[2])::uuid
          and m.user_id = (select auth.uid())
      )
      and not exists (
        select 1
        from public.conversation_members a
        join public.conversation_members b on b.conversation_id = a.conversation_id
        join public.user_blocks x
          on (x.blocker_id = a.user_id and x.blocked_id = b.user_id)
          or (x.blocker_id = b.user_id and x.blocked_id = a.user_id)
        where a.conversation_id = ((storage.foldername(name))[2])::uuid
          and a.user_id = (select auth.uid())
          and b.user_id <> a.user_id
      )
    )
    or (
      (storage.foldername(name))[1] = 'group'
      and private.is_chat_group_member(((storage.foldername(name))[2])::uuid)
      and exists (
        select 1 from public.chat_groups g
        where g.id = ((storage.foldername(name))[2])::uuid and g.media_enabled
      )
    )
    or (
      (storage.foldername(name))[1] = 'community'
      and private.is_community_member(((storage.foldername(name))[2])::uuid)
      and exists (
        select 1 from public.communities c
        where c.id = ((storage.foldername(name))[2])::uuid and c.media_enabled
      )
    )
  )
);

-- Group/community bucket writes must respect both active membership and the
-- owning space's media-enabled setting.
drop policy if exists "group members upload own group media" on storage.objects;
create policy "group members upload own group media"
on storage.objects for insert to authenticated
with check (
  bucket_id = 'group-media'
  and (storage.foldername(name))[2] = (select auth.uid())::text
  and private.is_chat_group_member(((storage.foldername(name))[1])::uuid)
  and exists (
    select 1 from public.chat_groups g
    where g.id = ((storage.foldername(name))[1])::uuid and g.media_enabled
  )
);

drop policy if exists "community members upload own community media" on storage.objects;
create policy "community members upload own community media"
on storage.objects for insert to authenticated
with check (
  bucket_id = 'community-media'
  and (storage.foldername(name))[2] = (select auth.uid())::text
  and private.is_community_member(((storage.foldername(name))[1])::uuid)
  and exists (
    select 1 from public.communities c
    where c.id = ((storage.foldername(name))[1])::uuid and c.media_enabled
  )
);

