import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../features/aircob_ai/presentation/aircob_ai_page.dart';
import '../../features/auth/data/auth_repository.dart';
import '../../features/auth/domain/auth_providers.dart';
import '../../features/auth/presentation/auth_pages.dart';
import '../../features/calls/presentation/call_pages.dart';
import '../../features/camera/presentation/camera_editor_page.dart';
import '../../features/camera/presentation/camera_gallery_page.dart';
import '../../features/camera/presentation/camera_page.dart';
import '../../features/discovery/presentation/discovery_page.dart';
import '../../features/discovery/presentation/discovery_post_detail_page.dart';
import '../../features/feed/presentation/feed_pages.dart';
import '../../features/groups_communities/presentation/groups_communities_pages.dart';
import '../../features/media/presentation/media_pages.dart';
import '../../features/messaging/presentation/messaging_pages.dart';
import '../../features/moments/presentation/moment_pages.dart';
import '../../features/music/presentation/music_pages.dart';
import '../../features/journal/presentation/journal_pages.dart';
import '../../features/journal/data/journal_offline_identity.dart';
import '../../features/profiles/presentation/profile_pages.dart';
import '../../features/stories/presentation/story_pages.dart';
import '../../features/video_studio/presentation/video_studio_pages.dart';
import '../../features/security/presentation/privacy_security_pages.dart';
import '../../features/legal/presentation/open_source_licenses_page.dart';
import '../../features/legal/presentation/legal_document_page.dart';

class _AuthRouterRefresh extends ChangeNotifier {
  _AuthRouterRefresh(Stream<AuthState> authEvents, this._client) {
    _subscription = authEvents.listen((AuthState state) {
      if (state.event == AuthChangeEvent.passwordRecovery) {
        passwordRecoveryInProgress = true;
      } else if (state.event == AuthChangeEvent.signedOut) {
        passwordRecoveryInProgress = false;
      }
      if (state.session != null) unawaited(_refreshRestriction());
      else { accountRestricted = false; restrictionDetails = const <String,dynamic>{}; }
      notifyListeners();
    }, onError: (Object error) {
      // A failed auth callback must cause route guards to re-check the session.
      notifyListeners();
    });
    unawaited(_refreshRestriction());
    _restrictionTimer = Timer.periodic(const Duration(seconds: 45), (_) => unawaited(_refreshRestriction()));
  }

  final SupabaseClient _client;
  late final StreamSubscription<AuthState> _subscription;
  late final Timer _restrictionTimer;
  bool passwordRecoveryInProgress = false;
  bool accountRestricted = false;
  Map<String,dynamic> restrictionDetails = const <String,dynamic>{};

  Future<void> _refreshRestriction() async {
    if (_client.auth.currentUser == null) {
      if (accountRestricted) { accountRestricted = false; restrictionDetails = const <String,dynamic>{}; notifyListeners(); }
      return;
    }
    try {
      final result = await _client.rpc('connectly_get_account_restriction');
      final details = result is Map ? Map<String,dynamic>.from(result) : const <String,dynamic>{};
      final restricted = details['restricted'] == true;
      if (restricted != accountRestricted || details.toString() != restrictionDetails.toString()) {
        accountRestricted = restricted;
        restrictionDetails = details;
        notifyListeners();
      }
    } catch (_) { /* A transient status-check failure must not sign a user out. */ }
  }

  @override
  void dispose() {
    unawaited(_subscription.cancel());
    _restrictionTimer.cancel();
    super.dispose();
  }
}

final Provider<GoRouter> appRouterProvider = Provider<GoRouter>((Ref ref) {
  final AuthRepository repository = ref.watch(authRepositoryProvider);
  final _AuthRouterRefresh refresh = _AuthRouterRefresh(repository.authStateChanges, Supabase.instance.client);
  final GoRouter router = GoRouter(
    initialLocation: '/splash',
    refreshListenable: refresh,
    redirect: (context, state) {
      final String path = state.uri.path;
      if (refresh.passwordRecoveryInProgress && path != '/reset-password') {
        return '/reset-password';
      }
      if (refresh.accountRestricted && !{'/account-restricted','/security/reports'}.contains(path)) return '/account-restricted';
      if (!refresh.accountRestricted && path == '/account-restricted') return '/splash';
      if (path == '/splash') return null;
      final bool hasSession = repository.currentSession != null;
      if (!hasSession && path.startsWith('/journal') && JournalOfflineIdentity.cachedUserId != null) return null;
      const Set<String> publicRoutes = <String>{
        '/welcome', '/onboarding', '/login', '/register',
        '/verify-email', '/forgot-password',
      };
      if (!hasSession && !publicRoutes.contains(path) && !path.startsWith('/legal/')) return '/welcome';
      if (hasSession && publicRoutes.contains(path)) return '/splash';
      return null;
    },
    routes: <RouteBase>[
      GoRoute(path: '/splash', builder: (context, state) => SplashPage(repository: repository)),
      GoRoute(path: '/welcome', builder: (context, state) => const WelcomePage()),
      GoRoute(path: '/onboarding', builder: (context, state) => const OnboardingPage()),
      GoRoute(path: '/register', builder: (context, state) => RegisterPage(repository: repository)),
      GoRoute(path: '/account-restricted', builder: (context, state) => AccountRestrictedPage(details: refresh.restrictionDetails)),
      GoRoute(path: '/login', builder: (context, state) => LoginPage(repository: repository)),
      GoRoute(path: '/verify-email', builder: (context, state) => VerifyEmailPage(repository: repository, email: state.extra is String ? state.extra! as String : '')),
      GoRoute(path: '/forgot-password', builder: (context, state) => ForgotPasswordPage(repository: repository)),
      GoRoute(path: '/reset-password', builder: (context, state) => ResetPasswordPage(repository: repository)),
      GoRoute(path: '/username', builder: (context, state) => UsernamePage(repository: repository)),
      GoRoute(path: '/profile-setup', builder: (context, state) => ProfileSetupPage(repository: repository)),
      GoRoute(path: '/phone-verification', builder: (context, state) => PhoneVerificationPage(repository: repository)),
      GoRoute(path: '/sessions', builder: (context, state) => SessionManagementPage(repository: repository)),
      GoRoute(path: '/mfa-challenge', builder: (context, state) => const MfaChallengePage()),
      GoRoute(path: '/security/privacy', builder: (context, state) => const PrivacySecurityPage()),
      GoRoute(path: '/security/devices', builder: (context, state) => const DeviceSessionsPage()),
      GoRoute(path: '/security/reports', builder: (context, state) => const MyReportsPage()),
      GoRoute(path: '/legal/licenses', builder: (context, state) => const OpenSourceLicensesPage()),
      GoRoute(path: '/legal/:document', builder: (context, state) => LegalDocumentPage(document: state.pathParameters['document']!)),
      GoRoute(path: '/moderation', builder: (context, state) => const ModerationQueuePage()),
      GoRoute(path: '/moderation/appeals', builder: (context, state) => const ModerationAppealsPage()),
      GoRoute(path: '/moderation/team', builder: (context, state) => const ModeratorTeamPage()),
      GoRoute(path: '/home', builder: (context, state) => const HomePage()),
      GoRoute(path: '/search', builder: (context, state) => const DiscoveryPage()),
      GoRoute(path: '/search/post/:postId', builder: (context, state) => DiscoveryPostDetailPage(postId: state.pathParameters['postId']!)),
      GoRoute(path: '/messages', builder: (context, state) => const ConversationsPage()),
      GoRoute(path: '/aircob', builder: (context, state) => AircobAiPage(initialContext: state.extra is Map<String, dynamic> ? state.extra as Map<String, dynamic> : null)),
      GoRoute(path: '/media', builder: (context, state) => const MediaLibraryPage()),
      GoRoute(path: '/calls', builder: (context, state) => const CallsHomePage()),
      GoRoute(path: '/camera', builder: (context, state) => const CameraPage()),
      GoRoute(path: '/camera/gallery', builder: (context, state) => const CameraGalleryPage()),
      GoRoute(path: '/camera/editor', builder: (context, state) { final data = state.extra is Map<String, dynamic> ? state.extra! as Map<String, dynamic> : <String, dynamic>{}; return CameraEditorPage(path: data['path'] as String? ?? '', video: data['video'] as bool? ?? false, initialFilter: data['filter'] as String? ?? 'Original', beauty: data['beauty'] as double? ?? 0, backgroundEffect: data['background'] as String? ?? 'Off'); }),
      GoRoute(path: '/music', builder: (context, state) => const MusicPage()),
      GoRoute(path: '/video-studio', builder: (context, state) => const VideoStudioHomePage()),
      GoRoute(path: '/journal', builder: (context, state) => const JournalStartupGate(child: JournalHomePage())),
      GoRoute(path: '/journal/editor/:documentId', builder: (context, state) => JournalStartupGate(child: JournalEditorPage(documentId: state.pathParameters['documentId']!))),
      GoRoute(path: '/journal/pdf', builder: (context, state) => JournalStartupGate(child: JournalPdfPage(path: state.extra as String))),
      GoRoute(path: '/video-studio/editor', builder: (context, state) => VideoStudioEditorPage(projectId: state.extra as String)),
      GoRoute(path: '/music/now-playing', builder: (context, state) => const MusicNowPlayingGate()),
      GoRoute(path: '/call/:callId', builder: (context, state) => CallPage(callId: state.pathParameters['callId']!)),
      GoRoute(path: '/chat/:conversationId', builder: (context, state) => ChatPage(conversationId: state.pathParameters['conversationId']!, profile: state.extra is Map<String,dynamic> ? state.extra as Map<String,dynamic> : null)),
      GoRoute(path: '/groups', builder: (context, state) => const GroupHubPage()),
      GoRoute(path: '/group/:groupId', builder: (context, state) => GroupChatPage(groupId: state.pathParameters['groupId']!)),
      GoRoute(path: '/communities', builder: (context, state) => const CommunitiesPage()),
      GoRoute(path: '/community/:communityId/moderation', builder: (context, state) => CommunityModerationPage(communityId: state.pathParameters['communityId']!)),
      GoRoute(path: '/community/:communityId', builder: (context, state) => CommunityDetailPage(communityId: state.pathParameters['communityId']!, initialChannelId: state.uri.queryParameters['channel'])),
      GoRoute(path: '/moments', builder: (context, state) => const MomentsPage()),
      GoRoute(path: '/create-moment', builder: (context, state) { final data = state.extra is Map<String, dynamic> ? state.extra! as Map<String, dynamic> : <String, dynamic>{}; return MomentCreatePage(initialVideoPath: data['videoPath'] as String?); }),
      GoRoute(path: '/moment-bookmarks', builder: (context, state) => const MomentBookmarksPage()),
      GoRoute(path: '/moment-view', builder: (context, state) => MomentViewerPage(moment: state.extra as Map<String, dynamic>)),
      GoRoute(path: '/create-post', builder: (context, state) => const CreatePostPage()),
      GoRoute(path: '/saved-posts', builder: (context, state) => const SavedPostsPage()),
      GoRoute(path: '/create-story', builder: (context, state) => const StoryCreatePage()),
      GoRoute(path: '/stories', builder: (context, state) { final Map<String, dynamic> extra = state.extra is Map<String, dynamic> ? state.extra! as Map<String, dynamic> : <String, dynamic>{}; final List<Map<String, dynamic>> stories = (extra['stories'] as List<dynamic>? ?? <dynamic>[]).whereType<Map<String, dynamic>>().toList(); return StoryViewerPage(stories: stories, initialIndex: extra['index'] as int? ?? 0); }),
      GoRoute(path: '/story-archive', builder: (context, state) => const StoryArchivePage()),
      GoRoute(path: '/story-viewers/:storyId', builder: (context, state) => StoryViewersPage(storyId: state.pathParameters['storyId']!)),
      GoRoute(path: '/story-replies/:storyId', builder: (context, state) => StoryRepliesPage(storyId: state.pathParameters['storyId']!)),
      GoRoute(path: '/profile', builder: (context, state) => const ProfilePage()),
      GoRoute(path: '/profile/:userId', builder: (context, state) => ProfilePage(userId: state.pathParameters['userId'])),
      GoRoute(path: '/edit-profile', builder: (context, state) => const EditProfilePage()),
      GoRoute(path: '/profile-settings', builder: (context, state) => const ProfileSettingsPage()),
      GoRoute(path: '/follow-requests', builder: (context, state) => const FollowRequestsPage()),
      GoRoute(path: '/connections/:userId/:kind', builder: (context, state) => ConnectionsPage(userId: state.pathParameters['userId']!, followers: state.pathParameters['kind'] == 'followers')),
      GoRoute(path: '/find-people', builder: (context, state) => const DiscoveryPage(initialCategory: 'users')),
      GoRoute(path: '/blocked-users', builder: (context, state) => const ModeratedUsersPage(blocked: true)),
      GoRoute(path: '/restricted-users', builder: (context, state) => const ModeratedUsersPage(blocked: false)),
    ],
  );
  ref.onDispose(() {
    refresh.dispose();
    router.dispose();
  });
  return router;
});
