-- Replace recursive RLS subqueries with composite ownership foreign keys.
drop policy if exists "Users create their own journal folders" on public.journal_folders;
create policy "Users create their own journal folders" on public.journal_folders
  for insert to authenticated with check ((select auth.uid()) = owner_id);
drop policy if exists "Users update their own journal folders" on public.journal_folders;
create policy "Users update their own journal folders" on public.journal_folders
  for update to authenticated using ((select auth.uid()) = owner_id)
  with check ((select auth.uid()) = owner_id);
drop policy if exists "Users create their own journal documents" on public.journal_documents;
create policy "Users create their own journal documents" on public.journal_documents
  for insert to authenticated with check ((select auth.uid()) = owner_id);
drop policy if exists "Users update their own journal documents" on public.journal_documents;
create policy "Users update their own journal documents" on public.journal_documents
  for update to authenticated using ((select auth.uid()) = owner_id)
  with check ((select auth.uid()) = owner_id);
alter table public.journal_folders
  add constraint journal_folders_owner_parent_fk
  foreign key (owner_id, parent_id)
  references public.journal_folders(owner_id, id);
alter table public.journal_documents
  add constraint journal_documents_owner_folder_fk
  foreign key (owner_id, folder_id)
  references public.journal_folders(owner_id, id);
