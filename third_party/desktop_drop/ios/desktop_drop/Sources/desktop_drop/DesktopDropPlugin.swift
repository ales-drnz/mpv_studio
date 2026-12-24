import Flutter
import UIKit

/// Takes files dragged from another app onto the window: Split View and
/// Stage Manager on an iPad, a held drag carried over on an iPhone.
public class DesktopDropPlugin: NSObject, FlutterPlugin, UIDropInteractionDelegate {
  private let channel: FlutterMethodChannel
  private weak var target: UIView?

  init(channel: FlutterMethodChannel) {
    self.channel = channel
  }

  public static func register(with registrar: FlutterPluginRegistrar) {
    let channel = FlutterMethodChannel(name: "desktop_drop", binaryMessenger: registrar.messenger())
    let instance = DesktopDropPlugin(channel: channel)
    registrar.addMethodCallDelegate(instance, channel: channel)
    // With scenes the plugins register before there is a window.
    NotificationCenter.default.addObserver(
      instance, selector: #selector(windowBecameKey(_:)),
      name: UIWindow.didBecomeKeyNotification, object: nil)
  }

  @objc private func windowBecameKey(_ notification: Notification) {
    guard let window = notification.object as? UIWindow,
      let view = (window.rootViewController as? FlutterViewController)?.view,
      view !== target
    else { return }
    view.addInteraction(UIDropInteraction(delegate: self))
    target = view
  }

  public func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    switch call.method {
    case "isBesideAnotherApp":
      guard let window = target?.window, let screen = window.windowScene?.screen else {
        result(false)
        return
      }
      result(
        window.bounds.width < screen.bounds.width - 1
          || window.bounds.height < screen.bounds.height - 1)
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  private func position(_ session: UIDropSession) -> [Double] {
    guard let view = target else { return [0, 0] }
    let point = session.location(in: view)
    return [Double(point.x), Double(point.y)]
  }

  public func dropInteraction(
    _ interaction: UIDropInteraction, canHandle session: UIDropSession
  ) -> Bool {
    // Any file or folder: the app says what it cannot play.
    session.hasItemsConforming(toTypeIdentifiers: ["public.data", "public.folder"])
  }

  public func dropInteraction(
    _ interaction: UIDropInteraction, sessionDidEnter session: UIDropSession
  ) {
    channel.invokeMethod("entered", arguments: position(session))
  }

  public func dropInteraction(
    _ interaction: UIDropInteraction, sessionDidUpdate session: UIDropSession
  ) -> UIDropProposal {
    channel.invokeMethod("updated", arguments: position(session))
    return UIDropProposal(operation: .copy)
  }

  public func dropInteraction(
    _ interaction: UIDropInteraction, sessionDidExit session: UIDropSession
  ) {
    channel.invokeMethod("exited", arguments: nil)
  }

  /// The system lends each file only while its handler runs: it is copied
  /// into the caches there, and Dart gets the path of the copy.
  public func dropInteraction(
    _ interaction: UIDropInteraction, performDrop session: UIDropSession
  ) {
    let providers = session.items.map { $0.itemProvider }
    var paths = [String?](repeating: nil, count: providers.count)
    let group = DispatchGroup()
    for (index, provider) in providers.enumerated() {
      guard let type = provider.registeredTypeIdentifiers.first else { continue }
      group.enter()
      provider.loadFileRepresentation(forTypeIdentifier: type) { url, error in
        let path = url.flatMap(Self.copy)
        if path == nil {
          NSLog("desktop_drop: could not read a dropped file: \(String(describing: error))")
        }
        DispatchQueue.main.async {
          // What could not be read keeps its name, for the app to refuse.
          paths[index] = path ?? provider.suggestedName ?? "unreadable"
          group.leave()
        }
      }
    }
    group.notify(queue: .main) { [channel] in
      channel.invokeMethod("performOperation", arguments: paths.compactMap { $0 })
    }
  }

  private static func copy(_ url: URL) -> String? {
    let files = FileManager.default
    guard let caches = files.urls(for: .cachesDirectory, in: .userDomainMask).first else {
      return nil
    }
    let folder = caches.appendingPathComponent("drops/\(UUID().uuidString)", isDirectory: true)
    let copy = folder.appendingPathComponent(url.lastPathComponent)
    do {
      try files.createDirectory(at: folder, withIntermediateDirectories: true)
      try files.copyItem(at: url, to: copy)
      return copy.path
    } catch {
      return nil
    }
  }
}
