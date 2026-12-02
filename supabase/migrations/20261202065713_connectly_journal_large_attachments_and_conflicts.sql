-- Preserve the source document relationship for a conflict-copy document so
-- the UI can offer a direct path back to the local/original version.
alter table public.journal_documents
  add column if not exists conflict_of_id uuid;

-- Supabase Free projects cap global uploads at 50 MB. Keep the Journal bucket
-- slightly below that ceiling while allowing substantially larger files than
-- the previous 25 MiB limit.
alter table public.journal_attachments
  drop constraint if exists journal_attachments_size_bytes_check;

alter table public.journal_attachments
  add constraint journal_attachments_size_bytes_check
  check (size_bytes between 0 and 47185920);

update storage.buckets
set file_size_limit = 47185920,
    public = false
where id = 'connectly-documents';
