alter table public.story_media add constraint story_media_one_per_story unique (story_id);
