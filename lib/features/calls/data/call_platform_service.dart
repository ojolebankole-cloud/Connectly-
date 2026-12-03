import 'dart:async';
import 'dart:convert';

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_callkit_incoming/entities/entities.dart';
import 'package:flutter_callkit_incoming/flutter_callkit_incoming.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Native incoming-call UI and push registration.
///
/// Android uses FCM high-priority data messages + the plugin's self-managed
/// Telecom ConnectionService. iOS uses PushKit + CallKit. Push delivery is
/// best-effort until the owner configures the platform credentials.
class CallPlatformService {
  CallPlatformService._();

  static final CallPlatformService instance = CallPlatformService._();
  static final StreamController<Map<String,dynamic>> messageNotificationTaps = StreamController<Map<String,dynamic>>.broadcast();
  static const String _pendingMessageNotificationKey = 'connectly.pending_message_notification';
  SupabaseClient? _client;
  StreamSubscription<String>? _tokenRefresh;
  StreamSubscription<AuthState>? _authChanges;
  StreamSubscription<RemoteMessage>? _foregroundMessages;
  StreamSubscription<RemoteMessage>? _openedMessages;
  bool _initialized = false;
  bool _prepared = false;
  final Set<String> _shownCallIds = <String>{};
  final FlutterLocalNotificationsPlugin _localNotifications = FlutterLocalNotificationsPlugin();
  bool _localNotificationsReady = false;

  void prepareForLaunch() {
    if (_prepared) return;
    _prepared = true;
    FirebaseMessaging.onBackgroundMessage(connectlyFcmBackgroundHandler);
    FlutterCallkitIncoming.acceptCallHandle((data) {
      final extra = data['extra'] is Map ? data['extra'] as Map : const {};
      final id = (data['id'] ?? extra['callId'])?.toString();
      if (id != null && id.isNotEmpty) {
        SharedPreferences.getInstance().then((prefs) =>
          prefs.setString('connectly.pending_call_accept', id));
      }
    });
  }

  Future<void> initialize(SupabaseClient client) async {
    if (_initialized) return;
    prepareForLaunch();
    _client = client;
    _initialized = true;

    if (defaultTargetPlatform != TargetPlatform.android &&
        defaultTargetPlatform != TargetPlatform.iOS) {
      return;
    }

    try {
      if (Firebase.apps.isEmpty) {
        await Firebase.initializeApp();
      }
      final messaging = FirebaseMessaging.instance;
      await messaging.requestPermission(
        alert: true,
        badge: true,
        sound: true,
        provisional: false,
      );
      try { await _initializeLocalNotifications(); } catch (_) { _localNotificationsReady = false; }
      if (defaultTargetPlatform == TargetPlatform.android) {
        try { await FlutterCallkitIncoming.requestNotificationPermission({
          'title': 'Connectly call alerts',
          'rationaleMessagePermission': 'Allow notifications so incoming calls can ring and appear on your lock screen.',
          'postNotificationMessageRequired': 'Enable Connectly notifications in Settings to receive incoming calls.',
        }); } catch (_) {}
      }
      await _registerCurrentDeviceTokens();
      _tokenRefresh = messaging.onTokenRefresh.listen((value) {
        _registerDeviceToken(value, 'fcm');
      });
      _foregroundMessages = FirebaseMessaging.onMessage.listen((message) async {
        if (message.data['type'] == 'connectly_message') {
          await _showMessageNotification(message);
        } else {
          await showIncomingFromPush(message.data);
        }
      });
      _openedMessages = FirebaseMessaging.onMessageOpenedApp.listen((message) {
        if (message.data['type'] == 'connectly_message') {
          unawaited(_queueMessageNotificationTap(message.data));
        } else {
          unawaited(showIncomingFromPush(message.data));
        }
      });
      final initial = await messaging.getInitialMessage();
      if (initial != null) {
        if (initial.data['type'] == 'connectly_message') {
          await _queueMessageNotificationTap(initial.data);
        } else {
          await showIncomingFromPush(initial.data);
        }
      }
      final launchDetails = await _localNotifications.getNotificationAppLaunchDetails();
      final localPayload = launchDetails?.notificationResponse?.payload;
      if (launchDetails?.didNotificationLaunchApp == true && localPayload != null && localPayload.isNotEmpty) {
        try { await _queueMessageNotificationTap(Map<String,dynamic>.from(jsonDecode(localPayload) as Map)); } catch (_) {}
      }
    } catch (_) {
      // No Firebase project files/credentials yet: foreground Realtime calling
      // remains available and no app startup failure is introduced.
    }

    _authChanges = client.auth.onAuthStateChange.listen((event) {
      if (event.event == AuthChangeEvent.signedIn) {
        _registerCurrentDeviceTokens();
      }
    });

    if (defaultTargetPlatform == TargetPlatform.iOS) {
      try {
        final voipToken = await FlutterCallkitIncoming.getDevicePushTokenVoIP();
        if (voipToken != null && voipToken.isNotEmpty) {
          await _registerDeviceToken(voipToken, 'apns_voip');
        }
      } catch (_) {
        // PushKit token is available only on a provisioned physical iOS device.
      }
    }
  }

  Future<void> _registerCurrentDeviceTokens() async {
    try {
      final fcm = await FirebaseMessaging.instance.getToken();
      if (fcm != null && fcm.isNotEmpty) await _registerDeviceToken(fcm, 'fcm');
    } catch (_) {}
    if (defaultTargetPlatform == TargetPlatform.iOS) {
      await registerVoipTokenIfAvailable();
    }
  }

  Future<String?> takePendingAcceptedCall() async {
    final prefs = await SharedPreferences.getInstance();
    final id = prefs.getString('connectly.pending_call_accept');
    if (id != null) await prefs.remove('connectly.pending_call_accept');
    return id;
  }

  Future<void> unregisterCurrentDevice() async {
    final client = _client;
    if (client == null || client.auth.currentUser == null) return;
    final tokens = <Map<String, String>>[];
    try {
      final fcm = await FirebaseMessaging.instance.getToken();
      if (fcm != null && fcm.isNotEmpty) {
        tokens.add({'token': fcm, 'token_type': 'fcm'});
      }
    } catch (_) {}
    if (defaultTargetPlatform == TargetPlatform.iOS) {
      try {
        final voip = await FlutterCallkitIncoming.getDevicePushTokenVoIP();
        if (voip != null && voip.isNotEmpty) {
          tokens.add({'token': voip, 'token_type': 'apns_voip'});
        }
      } catch (_) {}
    }
    for (final item in tokens) {
      if (item['token_type'] == 'fcm') {
        try { await client.functions.invoke('connectly-register-message-device', body: {'token': item['token'], 'platform': defaultTargetPlatform == TargetPlatform.iOS ? 'ios' : 'android', 'remove': true}); } catch (_) {}
      }
      try {
        await client.functions.invoke(
          'connectly-register-call-device',
          body: {
            ...item,
            'platform': defaultTargetPlatform == TargetPlatform.iOS ? 'ios' : 'android',
            'remove': true,
          },
        );
      } catch (_) {}
    }
  }

  Future<void> registerVoipTokenIfAvailable() async {
    if (defaultTargetPlatform != TargetPlatform.iOS) return;
    try {
      final token = await FlutterCallkitIncoming.getDevicePushTokenVoIP();
      if (token != null && token.isNotEmpty) {
        await _registerDeviceToken(token, 'apns_voip');
      }
    } catch (_) {}
  }

  Future<void> _registerDeviceToken(String token, String tokenType) async {
    final client = _client;
    if (client == null || client.auth.currentUser == null) return;
    final platform = defaultTargetPlatform == TargetPlatform.iOS ? 'ios' : 'android';
    try {
      await client.functions.invoke(
        'connectly-register-call-device',
        body: {'token': token, 'token_type': tokenType, 'platform': platform},
      );
    } catch (_) {
      // Call-push registration is independent from message-push registration.
    }
    if (tokenType == 'fcm') {
      try {
        await client.functions.invoke('connectly-register-message-device',
          body: {'token': token, 'platform': platform});
      } catch (_) {
        // The next launch/token refresh retries registration.
      }
    }
  }

  Future<void> _initializeLocalNotifications() async {
    if (_localNotificationsReady) return;
    const settings = InitializationSettings(
      android: AndroidInitializationSettings('ic_connectly_notification'),
      iOS: DarwinInitializationSettings(
        requestAlertPermission: false,
        requestBadgePermission: false,
        requestSoundPermission: false,
      ),
    );
    await _localNotifications.initialize(
      settings: settings,
      onDidReceiveNotificationResponse: (response) {
        final payload = response.payload;
        if (payload == null || payload.isEmpty) return;
        try {
          unawaited(_queueMessageNotificationTap(Map<String,dynamic>.from(jsonDecode(payload) as Map)));
        } catch (_) {}
      },
    );
    await _localNotifications.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>()
        ?.createNotificationChannel(const AndroidNotificationChannel(
          'connectly_messages', 'Messages',
          description: 'Direct messages, group messages and community replies.',
          importance: Importance.high,
        ));
    _localNotificationsReady = true;
  }

  Future<void> _showMessageNotification(RemoteMessage message) async {
    if (!_localNotificationsReady) return;
    final data = Map<String,dynamic>.from(message.data);
    final idText = (data['message_id'] ?? data['notification_id'] ?? message.messageId ?? DateTime.now().microsecondsSinceEpoch.toString()).toString();
    final id = idText.codeUnits.fold<int>(0, (value, unit) => ((value * 31) + unit) & 0x7fffffff);
    final title = message.notification?.title ?? 'Connectly';
    final body = message.notification?.body ?? 'You have a new message';
    await _localNotifications.show(
      id: id,
      title: title,
      body: body,
      notificationDetails: const NotificationDetails(
        android: AndroidNotificationDetails(
          'connectly_messages', 'Messages',
          channelDescription: 'Direct messages, group messages and community replies.',
          importance: Importance.high,
          priority: Priority.high,
          icon: 'ic_connectly_notification',
          visibility: NotificationVisibility.private,
        ),
        iOS: DarwinNotificationDetails(presentAlert: true, presentBadge: true, presentSound: true),
      ),
      payload: jsonEncode(data),
    );
  }

  Future<void> _queueMessageNotificationTap(Map<String,dynamic> data) async {
    if (data['type'] != 'connectly_message') return;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_pendingMessageNotificationKey, jsonEncode(data));
    messageNotificationTaps.add(Map<String,dynamic>.from(data));
  }

  Future<Map<String,dynamic>?> takePendingMessageNotification() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_pendingMessageNotificationKey);
    if (raw == null || raw.isEmpty) return null;
    await prefs.remove(_pendingMessageNotificationKey);
    try { return Map<String,dynamic>.from(jsonDecode(raw) as Map); } catch (_) { return null; }
  }

  Future<void> showIncomingFromPush(Map<String, dynamic> data) async {
    final callId = (data['callId'] ?? data['id'])?.toString();
    if (callId == null || callId.isEmpty) return;
    if (!_shownCallIds.add(callId)) return;
    final callType = data['callType']?.toString() ??
        ((data['isVideo'] == true || data['isVideo'] == 'true') ? 'video' : 'voice');
    final caller = data['callerName']?.toString() ??
        data['nameCaller']?.toString() ??
        'Connectly contact';
    final extra = <String, dynamic>{
      'callId': callId,
      'callType': callType,
      if (data['callActionToken'] != null) 'callActionToken': data['callActionToken'],
      if (data['callActionUrl'] != null) 'callActionUrl': data['callActionUrl'],
    };
    if (extra['callActionToken'] == null && _client?.auth.currentUser != null) {
      try {
        final issued = await _client!.functions.invoke(
          'connectly-call-action-token',
          body: {'call_id': callId},
        );
        if (issued.data is Map) {
          extra.addAll(Map<String, dynamic>.from(issued.data as Map));
        }
      } catch (_) {}
    }
    try {
      await FlutterCallkitIncoming.showCallkitIncoming(
        CallKitParams(
          id: callId,
          nameCaller: caller,
          appName: 'Connectly',
          handle: 'Connectly call',
          type: callType == 'video' ? 1 : 0,
          duration: 45000,
          extra: extra,
          missedCallNotification: const NotificationParams(
            showNotification: true,
            isShowCallback: false,
            subtitle: 'Missed Connectly call',
          ),
          android: const AndroidParams(
            textAccept: 'Answer',
            textDecline: 'Decline',
            isCustomNotification: true,
            isShowLogo: false,
            ringtonePath: 'system_ringtone_default',
            backgroundColor: '#17152B',
            actionColor: '#F05A72',
            textColor: '#FFFFFF',
            incomingCallNotificationChannelName: 'Incoming calls',
            missedCallNotificationChannelName: 'Missed calls',
            isShowFullLockedScreen: true,
          ),
          ios: const IOSParams(
            handleType: 'generic',
            supportsVideo: true,
            maximumCallGroups: 1,
            maximumCallsPerCallGroup: 1,
            audioSessionMode: 'default',
            audioSessionActive: true,
            supportsHolding: false,
            supportsGrouping: false,
            supportsUngrouping: false,
            ringtonePath: 'system_ringtone_default',
          ),
        ),
      );
    } catch (_) {
      _shownCallIds.remove(callId);
    }
  }

  Future<void> dispose() async {
    await _tokenRefresh?.cancel();
    await _authChanges?.cancel();
    await _foregroundMessages?.cancel();
    await _openedMessages?.cancel();
    try { await FlutterCallkitIncoming.endAllCalls(); } catch (_) {}
    _shownCallIds.clear();
    _initialized = false;
  }
}

@pragma('vm:entry-point')
Future<void> connectlyFcmBackgroundHandler(RemoteMessage message) async {
  WidgetsFlutterBinding.ensureInitialized();
  try {
    if (Firebase.apps.isEmpty) await Firebase.initializeApp();
  } catch (_) {}
  final data = message.data;
  final callId = (data['callId'] ?? data['id'])?.toString();
  if (callId == null || callId.isEmpty || data['type'] != 'incoming_call') {
    return;
  }
  await CallPlatformService.instance.showIncomingFromPush(data);
}
