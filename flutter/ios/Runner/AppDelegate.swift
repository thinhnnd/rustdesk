import UIKit
import Flutter
import AVFoundation

@main
@objc class AppDelegate: FlutterAppDelegate {
  private var rawOrientationToken: Int32 = 0
  private static let rotationModeKey = "mobile_rotation_mode"
  private var orientationChannelRegistered = false

  private func currentRotationMode() -> String {
    return UserDefaults.standard.string(forKey: Self.rotationModeKey) ?? "auto"
  }

  private func registerOrientationChannel(from window: UIWindow?) {
    guard !orientationChannelRegistered,
          let controller = window?.rootViewController as? FlutterViewController else {
      return
    }
    orientationChannelRegistered = true
    let channel = FlutterMethodChannel(
      name: "rustdesk/orientation",
      binaryMessenger: controller.binaryMessenger
    )
    channel.setMethodCallHandler { [weak self] call, result in
      guard let self = self else {
        result(nil)
        return
      }
      if call.method == "setRotationMode", let mode = call.arguments as? String {
        UserDefaults.standard.set(mode, forKey: Self.rotationModeKey)
        self.applyRotationMode(mode)
        result(nil)
      } else {
        result(FlutterMethodNotImplemented)
      }
    }
  }

  private func applyRotationMode(_ mode: String) {
    if mode == "portrait" {
      if #available(iOS 16.0, *) {
        for scene in UIApplication.shared.connectedScenes {
          if let windowScene = scene as? UIWindowScene {
            windowScene.requestGeometryUpdate(.iOS(interfaceOrientations: .portrait)) { error in
              NSLog("Orientation portrait lock error: %@", error.localizedDescription)
            }
            for window in windowScene.windows {
              window.rootViewController?.setNeedsUpdateOfSupportedInterfaceOrientations()
            }
          }
        }
      }
    } else if mode == "auto" {
      syncSceneOrientationWithHardware()
    } else if mode == "system" {
      if #available(iOS 16.0, *) {
        for scene in UIApplication.shared.connectedScenes {
          if let windowScene = scene as? UIWindowScene {
            for window in windowScene.windows {
              window.rootViewController?.setNeedsUpdateOfSupportedInterfaceOrientations()
            }
          }
        }
      }
    }
  }

  override func application(
    _ application: UIApplication,
    supportedInterfaceOrientationsFor window: UIWindow?
  ) -> UIInterfaceOrientationMask {
    return currentRotationMode() == "portrait" ? .portrait : .all
  }

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    do {
      // Mix remote audio with other apps while still respecting silent mode.
      try AVAudioSession.sharedInstance().setCategory(.ambient)
    } catch {
      NSLog("Failed to configure audio mixing: %@", error.localizedDescription)
    }
    dummyMethodToEnforceBundling()
    let result = super.application(application, didFinishLaunchingWithOptions: launchOptions)
    registerOrientationChannel(from: self.window)
    setupHardwareOrientationSync()
    return result
  }

  override func applicationDidBecomeActive(_ application: UIApplication) {
    super.applicationDidBecomeActive(application)
    syncSceneOrientationWithHardware()
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { [weak self] in
      self?.syncSceneOrientationWithHardware()
    }
  }

  private func setupHardwareOrientationSync() {
    UIDevice.current.beginGeneratingDeviceOrientationNotifications()
    NotificationCenter.default.addObserver(
      self,
      selector: #selector(handleDeviceOrientationChanged),
      name: UIDevice.orientationDidChangeNotification,
      object: nil
    )

    notify_register_dispatch(
      "com.apple.backboardd.rawOrientation",
      &rawOrientationToken,
      DispatchQueue.main
    ) { [weak self] _ in
      self?.syncSceneOrientationWithHardware()
    }

    DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { [weak self] in
      self?.syncSceneOrientationWithHardware()
    }
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { [weak self] in
      self?.syncSceneOrientationWithHardware()
    }
  }

  @objc private func handleDeviceOrientationChanged() {
    syncSceneOrientationWithHardware()
  }

  private func syncSceneOrientationWithHardware() {
    guard currentRotationMode() == "auto" else { return }
    var rawState: UInt64 = 0
    if rawOrientationToken != 0 {
      notify_get_state(rawOrientationToken, &rawState)
    } else {
      var tempToken: Int32 = 0
      if notify_register_check("com.apple.backboardd.rawOrientation", &tempToken) == NOTIFY_STATUS_OK {
        notify_get_state(tempToken, &rawState)
        notify_cancel(tempToken)
      }
    }

    var targetMask: UIInterfaceOrientationMask?
    // backboardd rawOrientation values:
    // 1 = portrait, 2 = portraitUpsideDown, 3 = device landscapeLeft, 4 = device landscapeRight
    switch rawState {
    case 1:
      targetMask = .portrait
    case 2:
      targetMask = .portraitUpsideDown
    case 3:
      targetMask = .landscapeRight
    case 4:
      targetMask = .landscapeLeft
    default:
      switch UIDevice.current.orientation {
      case .portrait:
        targetMask = .portrait
      case .portraitUpsideDown:
        targetMask = .portraitUpsideDown
      case .landscapeLeft:
        targetMask = .landscapeRight
      case .landscapeRight:
        targetMask = .landscapeLeft
      default:
        break
      }
    }

    guard let mask = targetMask else { return }
    if #available(iOS 16.0, *) {
      for scene in UIApplication.shared.connectedScenes {
        if let windowScene = scene as? UIWindowScene {
          windowScene.requestGeometryUpdate(.iOS(interfaceOrientations: mask)) { error in
            NSLog("Orientation sync error: %@", error.localizedDescription)
          }
          for window in windowScene.windows {
            window.rootViewController?.setNeedsUpdateOfSupportedInterfaceOrientations()
          }
        }
      }
    }
  }

  // With the UIScene life cycle, the FlutterViewController only exists once the scene
  // connects, and FlutterAppDelegate reaches its engine through `window`. A launch URL
  // also arrives with the scene instead of in launchOptions, so forward it to plugins here.
  func sceneWillConnect(window: UIWindow?, launchURL: URL?) {
    self.window = window
    GeneratedPluginRegistrant.register(with: self)
    var launchOptions: [UIApplication.LaunchOptionsKey: Any] = [:]
    if let launchURL = launchURL {
      launchOptions[.url] = launchURL
    }
    _ = super.application(UIApplication.shared, didFinishLaunchingWithOptions: launchOptions)
    registerOrientationChannel(from: self.window)
  }

  public func dummyMethodToEnforceBundling() {
      dummy_method_to_enforce_bundling();
    session_get_rgba(nil, 0);
  }
}
