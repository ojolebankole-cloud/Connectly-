-- Connectly Journal & Documents: owner-scoped cloud records and private file storage.
create table if not exists public.journal_folders (
  id uuid primary key,
  owner_id uuid not null references auth.users(id) on delete cascade,
  parent_id uuid null references public.journal_folders(id) on delete set null,
  name text not null check (char_length(btrim(name)) between 1 and 80),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  deleted_at timestamptz null,
  unique (owner_id, id)
);

create index if not exists journal_folders_owner_updated_idx
  on public.journal_folders(owner_id, updated_at desc);

create table if not exists public.journal_documents (
  id uuid primary key,
  owner_id uuid not null references auth.users(id) on delete cascade,
  folder_id uuid null,
  title text not null default 'Untitled' check (char_length(title) between 1 and 240),
  content_delta jsonb not null default '[{"insert":"\\n"}]'::jsonb
    check (jsonb_typeof(content_delta) = 'array' and octet_length(content_delta::text) <= 1048576),
  plain_text text not null default '' check (octet_length(plain_text) <= 1048576),
  is_pinned boolean not null default false,
  revision integer not null default 1 check (revision > 0),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  deleted_at timestamptz null,
  constraint journal_documents_owner_id_id_unique unique (owner_id, id)
);

create index if not exists journal_documents_owner_updated_idx
  on public.journal_documents(owner_id, updated_at desc);
create index if not exists journal_documents_owner_folder_idx
  on public.journal_documents(owner_id, folder_id) where deleted_at is null;

create table if not exists public.journal_document_versions (
  id uuid primary key default gen_random_uuid(),
  owner_id uuid not null references auth.users(id) on delete cascade,
  document_id uuid not null,
  title text not null,
  content_delta jsonb not null check (jsonb_typeof(content_delta) = 'array' and octet_length(content_delta::text) <= 1048576),
  revision integer not null check (revision > 0),
  created_at timestamptz not null default now(),
  foreign key (owner_id, document_id) references public.journal_documents(owner_id, id) on delete cascade
);
create index if not exists journal_document_versions_owner_document_idx
  on public.journal_document_versions(owner_id, document_id, created_at desc);

create table if not exists public.journal_attachments (
  id uuid primary key,
  owner_id uuid not null references auth.users(id) on delete cascade,
  document_id uuid not null,
  storage_path text not null unique,
  file_name text not null check (char_length(file_name) between 1 and 255),
  mime_type text not null check (char_length(mime_type) <= 160),
  size_bytes bigint not null check (size_bytes between 0 and 26214400),
  sha256 text not null check (sha256 ~ '^[0-9a-f]{64}$'),
  created_at timestamptz not null default now(),
  foreign key (owner_id, document_id) references public.journal_documents(owner_id, id) on delete cascade
);
create index if not exists journal_attachments_owner_document_idx
  on public.journal_attachments(owner_id, document_id);

alter table public.journal_folders enable row level security;
alter table public.journal_documents enable row level security;
alter table public.journal_document_versions enable row level security;
alter table public.journal_attachments enable row level security;

create policy "Users read their own journal folders" on public.journal_folders
  for select to authenticated using ((select auth.uid()) = owner_id);
create policy "Users create their own journal folders" on public.journal_folders
  for insert to authenticated with check ((select auth.uid()) = owner_id);
create policy "Users update their own journal folders" on public.journal_folders
  for update to authenticated using ((select auth.uid()) = owner_id) with check ((select auth.uid()) = owner_id);
create policy "Users delete their own journal folders" on public.journal_folders
  for delete to authenticated using ((select auth.uid()) = owner_id);

create policy "Users read their own journal documents" on public.journal_documents
  for select to authenticated using ((select auth.uid()) = owner_id);
create policy "Users create their own journal documents" on public.journal_documents
  for insert to authenticated with check ((select auth.uid()) = owner_id);
create policy "Users update their own journal documents" on public.journal_documents
  for update to authenticated using ((select auth.uid()) = owner_id) with check ((select auth.uid()) = owner_id);
create policy "Users delete their own journal documents" on public.journal_documents
  for delete to authenticated using ((select auth.uid()) = owner_id);

create policy "Users read their own journal versions" on public.journal_document_versions
  for select to authenticated using ((select auth.uid()) = owner_id);
create policy "Users append their own journal versions" on public.journal_document_versions
  for insert to authenticated with check ((select auth.uid()) = owner_id);

create policy "Users read their own journal attachments" on public.journal_attachments
  for select to authenticated using ((select auth.uid()) = owner_id);
create policy "Users register their own journal attachments" on public.journal_attachments
  for insert to authenticated with check ((select auth.uid()) = owner_id);
create policy "Users update their own journal attachments" on public.journal_attachments
  for update to authenticated using ((select auth.uid()) = owner_id) with check ((select auth.uid()) = owner_id);
create policy "Users remove their own journal attachments" on public.journal_attachments
  for delete to authenticated using ((select auth.uid()) = owner_id);

grant select, insert, update, delete on public.journal_folders to authenticated;
grant select, insert, update, delete on public.journal_documents to authenticated;
grant select, insert on public.journal_document_versions to authenticated;
grant select, insert, update, delete on public.journal_attachments to authenticated;
revoke all on public.journal_folders, public.journal_documents, public.journal_document_versions, public.journal_attachments from anon;

insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('connectly-documents', 'connectly-documents', false, 26214400,
  array['application/pdf','application/vnd.openxmlformats-officedocument.wordprocessingml.document','text/plain','image/jpeg','image/png','image/webp','application/octet-stream'])
on conflict (id) do update set public = false, file_size_limit = 26214400,
  allowed_mime_types = excluded.allowed_mime_types;

create policy "Journal owners read their private document files" on storage.objects
  for select to authenticated using (
    bucket_id = 'connectly-documents' and (storage.foldername(name))[1] = (select auth.uid())::text
  );
create policy "Journal owners upload their private document files" on storage.objects
  for insert to authenticated with check (
    bucket_id = 'connectly-documents' and (storage.foldername(name))[1] = (select auth.uid())::text
  );
create policy "Journal owners update their private document files" on storage.objects
  for update to authenticated using (
    bucket_id = 'connectly-documents' and (storage.foldername(name))[1] = (select auth.uid())::text
  ) with check (
    bucket_id = 'connectly-documents' and (storage.foldername(name))[1] = (select auth.uid())::text
  );
create policy "Journal owners delete their private document files" on storage.objects
  for delete to authenticated using (
    bucket_id = 'connectly-documents' and (storage.foldername(name))[1] = (select auth.uid())::text
  );
