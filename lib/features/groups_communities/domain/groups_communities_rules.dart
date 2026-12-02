class GroupsCommunitiesRules {
  const GroupsCommunitiesRules._();

  static bool validGroupName(String value) => value.trim().length >= 2 && value.trim().length <= 80;
  static bool validCommunityName(String value) => value.trim().length >= 2 && value.trim().length <= 80;

  static String communitySlug(String name, int suffix) {
    var base = name.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]+'), '-').replaceAll(RegExp(r'^-|-$'), '');
    if (base.length < 2) base = 'connectly';
    if (base.length > 35) base = base.substring(0, 35);
    return '$base-${suffix.clamp(1000, 9999)}';
  }

  static String channelName(String value) => value.trim().toLowerCase().replaceAll(RegExp(r'[^a-z0-9_-]+'), '-').replaceAll(RegExp(r'^-+|-+$'), '');

  static String messageTypeForMime(String mime) {
    if (mime.startsWith('image/')) return 'image';
    if (mime.startsWith('video/')) return 'video';
    return 'file';
  }

  static bool canPost({
    required bool activeMember,
    required bool moderator,
    required bool membersCanPost,
    required String channelType,
  }) {
    if (!activeMember) return false;
    if (moderator) return true;
    return membersCanPost && channelType == 'chat';
  }

  static bool canInvite({
    required bool activeMember,
    required bool administrator,
    required bool membersCanAdd,
  }) => activeMember && (administrator || membersCanAdd);
}
