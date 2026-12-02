# Stories feature

Milestone 6 adds a private-media, audience-aware 24-hour Stories experience.

- Horizontal Stories tray groups active stories by author and prioritizes unseen stories.
- Create one photo or video story at a time with an optional caption, audience and reply permission.
- Story viewer supports photo progression, full-screen video playback, reactions, replies and author controls.
- Authors can inspect viewers and replies, delete stories, and browse their private archive.
- Story media lives in the private `stories-media` Storage bucket; signed URLs are generated only after the database/storage RLS check.
- Active story visibility is enforced against `expires_at` in database policies, not just by client-side filtering. Expired stories are available only to their author when the story's archive snapshot is enabled.

Supported media: JPG/JPEG, PNG, WebP, GIF, MP4, MOV and WebM. One file per story, maximum 50 MB. Video playback uses `video_player` with the Windows Media Foundation implementation (`video_player_win`). Codec support still depends on the platform/device.

The archive preference applies to stories created after the preference is changed. Existing stories retain the archive choice recorded when they were published.
