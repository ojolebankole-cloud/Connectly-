import 'package:flutter_test/flutter_test.dart';
import 'package:connectly/features/groups_communities/domain/groups_communities_rules.dart';

void main() {
  group('GroupsCommunitiesRules', () {
    test('validates group and community names', () {
      expect(GroupsCommunitiesRules.validGroupName('Connectly Crew'), isTrue);
      expect(GroupsCommunitiesRules.validGroupName(' '), isFalse);
      expect(GroupsCommunitiesRules.validCommunityName('Data Circle'), isTrue);
      expect(GroupsCommunitiesRules.validCommunityName(List<String>.filled(81, 'x').join()), isFalse);
    });

    test('creates a bounded lowercase community slug', () {
      final slug = GroupsCommunitiesRules.communitySlug('Statistics & Data Science!', 1234);
      expect(slug, 'statistics-data-science-1234');
      expect(slug, matches(RegExp(r'^[a-z0-9][a-z0-9-]{1,38}[a-z0-9]$')));
      expect(GroupsCommunitiesRules.communitySlug('!!', 1234), 'connectly-1234');
    });

    test('normalizes channel names', () {
      expect(GroupsCommunitiesRules.channelName('  Study Group  '), 'study-group');
      expect(GroupsCommunitiesRules.channelName('news & updates'), 'news-updates');
    });

    test('restricts announcement posting to moderators', () {
      expect(GroupsCommunitiesRules.canPost(activeMember: true, moderator: false, membersCanPost: true, channelType: 'chat'), isTrue);
      expect(GroupsCommunitiesRules.canPost(activeMember: true, moderator: false, membersCanPost: true, channelType: 'announcement'), isFalse);
      expect(GroupsCommunitiesRules.canPost(activeMember: true, moderator: true, membersCanPost: false, channelType: 'announcement'), isTrue);
      expect(GroupsCommunitiesRules.canPost(activeMember: false, moderator: true, membersCanPost: true, channelType: 'chat'), isFalse);
    });

    test('honours group invitation permissions', () {
      expect(GroupsCommunitiesRules.canInvite(activeMember: true, administrator: false, membersCanAdd: true), isTrue);
      expect(GroupsCommunitiesRules.canInvite(activeMember: true, administrator: false, membersCanAdd: false), isFalse);
      expect(GroupsCommunitiesRules.canInvite(activeMember: false, administrator: true, membersCanAdd: true), isFalse);
    });

    test('maps uploaded media MIME types to message kinds', () {
      expect(GroupsCommunitiesRules.messageTypeForMime('image/jpeg'), 'image');
      expect(GroupsCommunitiesRules.messageTypeForMime('video/mp4'), 'video');
      expect(GroupsCommunitiesRules.messageTypeForMime('application/pdf'), 'file');
    });
  });
}
