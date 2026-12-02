-- A document may only be placed in a folder owned by the same authenticated user.
drop policy if exists "Users create their own journal folders" on public.journal_folders;
create policy "Users create their own journal folders" on public.journal_folders
  for insert to authenticated with check (
    (select auth.uid()) = owner_id and
    (parent_id is null or exists (
      select 1 from public.journal_folders parent
      where parent.id = parent_id and parent.owner_id = (select auth.uid()) and parent.deleted_at is null
    ))
  );
drop policy if exists "Users update their own journal folders" on public.journal_folders;
create policy "Users update their own journal folders" on public.journal_folders
  for update to authenticated using ((select auth.uid()) = owner_id) with check (
    (select auth.uid()) = owner_id and
    (parent_id is null or exists (
      select 1 from public.journal_folders parent
      where parent.id = parent_id and parent.owner_id = (select auth.uid()) and parent.deleted_at is null
    ))
  );
drop policy if exists "Users create their own journal documents" on public.journal_documents;
create policy "Users create their own journal documents" on public.journal_documents
  for insert to authenticated with check (
    (select auth.uid()) = owner_id and
    (folder_id is null or exists (
      select 1 from public.journal_folders folder
      where folder.id = folder_id and folder.owner_id = (select auth.uid()) and folder.deleted_at is null
    ))
  );
drop policy if exists "Users update their own journal documents" on public.journal_documents;
create policy "Users update their own journal documents" on public.journal_documents
  for update to authenticated using ((select auth.uid()) = owner_id) with check (
    (select auth.uid()) = owner_id and
    (folder_id is null or exists (
      select 1 from public.journal_folders folder
      where folder.id = folder_id and folder.owner_id = (select auth.uid()) and folder.deleted_at is null
    ))
  );
alter table public.journal_attachments
  add constraint journal_attachments_storage_owner_path_check
  check (storage_path like owner_id::text || '/%');
