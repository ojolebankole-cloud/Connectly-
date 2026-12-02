import AVFAudio
import CallKit
import Flutter
import PushKit
import UIKit
import UserNotifications
import WebRTC
import flutter_callkit_incoming

@main
@objc class AppDelegate: FlutterAppDelegate, PKPushRegistryDelegate, CallkitIncomingAppDelegate {
  private var voipRegistry: PKPushRegistry?

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    GeneratedPluginRegistrant.register(with: self)

    let registry = PKPushRegistry(queue: .main)
    registry.delegate = self
    registry.desiredPushTypes = [.voIP]
    voipRegistry = registry

    if #available(iOS 10.0, *) {
      UNUserNotificationCenter.current().delegate = self as UNUserNotificationCenterDelegate
    }

    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  override func userNotificationCenter(
    _ center: UNUserNotificationCenter,
    willPresent notification: UNNotification,
    withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
  ) {
    CallkitNotificationManager.shared.userNotificationCenter(
      center,
      willPresent: notification,
      withCompletionHandler: completionHandler
    )
  }

  override func userNotificationCenter(
    _ center: UNUserNotificationCenter,
    didReceive response: UNNotificationResponse,
    withCompletionHandler completionHandler: @escaping () -> Void
  ) {
    if response.actionIdentifier == CallkitNotificationManager.CALLBACK_ACTION {
      let data = response.notification.request.content.userInfo as? [String: Any]
      if let data {
        SwiftFlutterCallkitIncomingPlugin.sharedInstance?.sendCallbackEvent(data)
      }
    }
    completionHandler()
  }

  private func submitNativeCallAction(_ action: String, call: flutter_callkit_incoming.Call, completion: (() -> Void)? = nil) {
    let callData = call.data.toJSON() as? [String: Any] ?? [:]
    let extra = callData["extra"] as? [String: Any] ?? [:]
    guard
      let token = extra["callActionToken"] as? String,
      let endpoint = extra["callActionUrl"] as? String,
      let url = URL(string: endpoint),
      url.host == "bgribwhwsdpidawbevcg.supabase.co",
      url.path == "/functions/v1/connectly-call-action"
    else {
      completion?()
      return
    }

    var request = URLRequest(url: url)
    request.httpMethod = "POST"
    request.timeoutInterval = 3
    request.setValue("application/json", forHTTPHeaderField: "Content-Type")
    request.httpBody = try? JSONSerialization.data(withJSONObject: [
      "action": action,
      "token": token
    ])
    URLSession.shared.dataTask(with: request) { _, _, _ in
      if let completion {
        DispatchQueue.main.async { completion() }
      }
    }.resume()
  }

  // CallKit action callbacks also run when the Flutter engine is not active.
  // The short-lived signed token authorizes exactly one action for this call
  // and recipient; no Supabase service-role credential is present on-device.
  func onAccept(_ call: flutter_callkit_incoming.Call, _ action: CXAnswerCallAction) {
    submitNativeCallAction("accept", call: call) { action.fulfill() }
  }

  func onDecline(_ call: flutter_callkit_incoming.Call, _ action: CXEndCallAction) {
    submitNativeCallAction("decline", call: call) { action.fulfill() }
  }

  func onEnd(_ call: flutter_callkit_incoming.Call, _ action: CXEndCallAction) {
    submitNativeCallAction("end", call: call) { action.fulfill() }
  }

  func onTimeOut(_ call: flutter_callkit_incoming.Call) {
    submitNativeCallAction("timeout", call: call)
  }

  func providerDidReset() {}

  func didActivateAudioSession(_ audioSession: AVAudioSession) {
    RTCAudioSession.sharedInstance().audioSessionDidActivate(audioSession)
    RTCAudioSession.sharedInstance().isAudioEnabled = true
  }

  func didDeactivateAudioSession(_ audioSession: AVAudioSession) {
    RTCAudioSession.sharedInstance().audioSessionDidDeactivate(audioSession)
    RTCAudioSession.sharedInstance().isAudioEnabled = false
  }

  func pushRegistry(
    _ registry: PKPushRegistry,
    didUpdate credentials: PKPushCredentials,
    for type: PKPushType
  ) {
    guard type == .voIP else { return }
    let token = credentials.token.map { String(format: "%02x", $0) }.joined()
    SwiftFlutterCallkitIncomingPlugin.sharedInstance?.setDevicePushTokenVoIP(token)
  }

  func pushRegistry(
    _ registry: PKPushRegistry,
    didInvalidatePushTokenFor type: PKPushType
  ) {
    guard type == .voIP else { return }
    SwiftFlutterCallkitIncomingPlugin.sharedInstance?.setDevicePushTokenVoIP("")
  }

  func pushRegistry(
    _ registry: PKPushRegistry,
    didReceiveIncomingPushWith payload: PKPushPayload,
    for type: PKPushType,
    completion: @escaping () -> Void
  ) {
    guard type == .voIP else {
      completion()
      return
    }

    let values = payload.dictionaryPayload
    guard
      let id = values["id"] as? String,
      let caller = values["nameCaller"] as? String
    else {
      completion()
      return
    }

    let handle = values["handle"] as? String ?? "Connectly"
    let isVideo = values["isVideo"] as? Bool ?? false
    let callData = flutter_callkit_incoming.Data(
      id: id,
      nameCaller: caller,
      handle: handle,
      type: isVideo ? 1 : 0
    )
    callData.extra = values["extra"] as? [String: Any] ?? ["callId": id]

    if let plugin = SwiftFlutterCallkitIncomingPlugin.sharedInstance {
      plugin.showCallkitIncoming(callData, fromPushKit: true) {
        completion()
      }
    } else {
      completion()
    }
  }
}
