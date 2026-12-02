alter table public.messages add column message_type text not null default 'text' check(message_type in('text','sticker'));
alter table public.messages add column sticker_id uuid references public.stickers(id);
alter table public.messages add constraint message_content_type_check check((message_type='text' and char_length(btrim(body))>0) or (message_type='sticker' and sticker_id is not null));
create policy "conversation participants realtime receive" on realtime.messages for select to authenticated using(exists(select 1 from public.conversation_members m where m.conversation_id=split_part(realtime.topic(),':',2)::uuid and m.user_id=(select auth.uid())));
create policy "conversation participants realtime send" on realtime.messages for insert to authenticated with check(exists(select 1 from public.conversation_members m where m.conversation_id=split_part(realtime.topic(),':',2)::uuid and m.user_id=(select auth.uid())));
