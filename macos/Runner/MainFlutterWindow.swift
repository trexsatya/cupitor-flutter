import Cocoa
import FlutterMacOS
import UniformTypeIdentifiers
import WebKit
import webview_flutter_wkwebview

class MainFlutterWindow: NSWindow {
  // An embedded WKContentView may be the first responder rather than its
  // enclosing WKWebView. Walk the view ancestry to find the actual owner.
  // Do not consume Cmd+F from Flutter-only screens such as the EPUB reader.
  private var focusedWebView: WKWebView? {
    var view = firstResponder as? NSView
    while let current = view {
      if let webView = current as? WKWebView { return webView }
      view = current.superview
    }
    return nil
  }

  // Native WKWebView text input handles key equivalents before Flutter sees
  // them. Route find from any embedded page and browser shortcuts from the
  // main browser. Flutter handles shortcuts when its own widgets have focus.
  override func performKeyEquivalent(with event: NSEvent) -> Bool {
    let modifiers = event.modifierFlags.intersection([.command, .control, .option, .shift])
    if let webView = focusedWebView, event.type == .keyDown, modifiers == .command,
       let key = event.charactersIgnoringModifiers?.lowercased() {
      if key == "f" {
        if !event.isARepeat { webviewChannel?.invokeMethod("findShortcut", arguments: nil) }
        return true
      }
      if browserShortcutViews.contains(webView), let action = Self.browserShortcuts[key] {
        if !event.isARepeat { webviewChannel?.invokeMethod("browserShortcut", arguments: action) }
        return true
      }
    }
    return super.performKeyEquivalent(with: event)
  }

  private let browserShortcutViews = NSHashTable<WKWebView>.weakObjects()
  private static let browserShortcuts = [
    "l": "address", "r": "reload", "d": "addBookmark", "b": "bookmarks", ",": "tools",
    "t": "otherTab",
  ]

  override func awakeFromNib() {
    let flutterViewController = FlutterViewController()
    let windowFrame = self.frame
    self.contentViewController = flutterViewController
    self.setFrame(windowFrame, display: true)

    RegisterGeneratedPlugins(registry: flutterViewController)

    let recordingChannel = FlutterMethodChannel(
      name: "cupitor/perms",
      binaryMessenger: flutterViewController.engine.binaryMessenger)
    recordingChannel.setMethodCallHandler { [weak self] call, result in
      guard let self = self else { result(nil); return }
      self.audioRecording.handle(call, result: result)
    }
    self.recordingChannel = recordingChannel

    let adBlockChannel = FlutterMethodChannel(
      name: "cupitor/adblock",
      binaryMessenger: flutterViewController.engine.binaryMessenger)
    adBlockChannel.setMethodCallHandler { [weak self] call, result in
      self?.adBlocker.handle(call, result: result)
    }
    self.adBlockChannel = adBlockChannel
    let braveChannel = FlutterMethodChannel(name: "cupitor/brave_adblock", binaryMessenger: flutterViewController.engine.binaryMessenger)
    braveChannel.setMethodCallHandler { [weak self] call, result in
      guard call.method == "initialize", let args = call.arguments as? [String: Any],
        let directory = args["directory"] as? String else {
        result(FlutterMethodNotImplemented)
        return
      }
      BraveMacAdblock.shared.initialize(directory: directory) { status in
        if status["ready"] as? Bool == true, let self {
          self.adBlocker.activateBrave { error in
            if let error { result(["ready": false, "error": error.localizedDescription]) }
            else { result(status) }
          }
        } else { result(status) }
      }
    }

    // Dart passes a WebView's identifier (lib/mac_webview.dart) and we patch
    // the native WKWebView for what webview_flutter can't configure.
    let webviewChannel = FlutterMethodChannel(
      name: "cupitor/webview",
      binaryMessenger: flutterViewController.engine.binaryMessenger)
    webviewChannel.setMethodCallHandler { [weak self, weak flutterViewController] call, result in
      if call.method == "installFrameScript" {
        guard let args = call.arguments as? [String: Any],
          let script = args["script"] as? String, !script.isEmpty else {
          result(FlutterError(code: "invalid_script", message: "Missing frame script", details: nil))
          return
        }
        self?.frameScripts.setSource(script)
        result(nil)
        return
      }
      if call.method == "setWindowFullscreen" {
        self?.setPageFullscreen(call.arguments as? Bool ?? false)
        result(nil)
        return
      }
      if call.method == "appVersion" {
        // For About Cupitor: the version name and build number.
        let info = Bundle.main.infoDictionary
        result([
          "version": info?["CFBundleShortVersionString"] as? String ?? "",
          "build": info?["CFBundleVersion"] as? String ?? "",
        ])
        return
      }
      if call.method == "openBrowser" {
        guard let address = call.arguments as? String, let url = URL(string: address) else {
          result(false)
          return
        }
        result(self?.openBrowser(url) ?? false)
        return
      }
      guard call.method == "configureWebView" else {
        result(FlutterMethodNotImplemented)
        return
      }
      guard let registry = flutterViewController,
        let arguments = call.arguments as? [String: Any],
        let id = (arguments["id"] as? NSNumber)?.int64Value,
        let webView = FWFWebViewFlutterWKWebViewExternalAPI.webView(
          forIdentifier: id, withPluginRegistry: registry)
      else {
        result(false)
        return
      }
      if arguments["browserShortcuts"] as? Bool == true {
        self?.browserShortcutViews.add(webView)
      }
      // WKWebView refuses the HTML Fullscreen API unless this is on, so a
      // page's own fullscreen button (YouTube's, for one) does nothing.
      if #available(macOS 12.3, *) {
        webView.configuration.preferences.isElementFullscreenEnabled = true
      }
      JSPanelUIDelegate.install(on: webView)
      // Lets Safari's Develop menu inspect and profile the app's pages.
      if #available(macOS 13.3, *) {
        webView.isInspectable = true
      }
      if ResponsivenessProbe.enabled {
        ResponsivenessProbe.install(on: webView)
      }
      if let address = arguments["wordMapsPage"] as? String,
        let page = URL(string: address) {
        WordMapsFileBridge.install(on: webView, page: page)
      }
      self?.frameScripts.configure(webView)
      BraveMacAdblock.shared.configure(webView)
      self?.adBlocker.configure(webView) { error in
        if let error = error {
          result(FlutterError(code: "adblock_rules", message: error.localizedDescription, details: nil))
        } else {
          result(true)
        }
      }
    }
    self.webviewChannel = webviewChannel

    let center = NotificationCenter.default
    center.addObserver(forName: NSWindow.willCloseNotification, object: self, queue: .main) { [weak self] _ in
      self?.audioRecording.cancel()
    }
    for name in [NSWindow.willEnterFullScreenNotification, NSWindow.willExitFullScreenNotification] {
      center.addObserver(forName: name, object: self, queue: .main) { [weak self] _ in
        self?.fullscreenTransitioning = true
      }
    }
    center.addObserver(
      forName: NSWindow.didEnterFullScreenNotification, object: self, queue: .main
    ) { [weak self] _ in
      self?.fullscreenTransitioning = false
      self?.toggledByUs = false
      self?.convergeWindowFullscreen()
    }
    // When the user takes the window out of fullscreen (green button, Esc,
    // menu), page fullscreen follows it out.
    center.addObserver(
      forName: NSWindow.didExitFullScreenNotification, object: self, queue: .main
    ) { [weak self] _ in
      guard let self = self else { return }
      self.fullscreenTransitioning = false
      if self.toggledByUs {
        self.toggledByUs = false
        self.convergeWindowFullscreen()
      } else {
        self.windowFullscreenIsOurs = false
        self.pageWantsFullscreen = false
        self.webviewChannel?.invokeMethod("windowExitedFullscreen", arguments: nil)
      }
    }

    super.awakeFromNib()
  }

  private var webviewChannel: FlutterMethodChannel?
  private var recordingChannel: FlutterMethodChannel?
  private var adBlockChannel: FlutterMethodChannel?
  private let adBlocker = MacAdBlocker()
  private let audioRecording = NativeAudioRecording()
  private let frameScripts = FrameScriptInstaller()
  private lazy var browserWindows: BrowserWindows = {
    let browser = BrowserWindows()
    browser.configureView = { [weak self] view in
      self?.frameScripts.configure(view)
      BraveMacAdblock.shared.configure(view)
      self?.adBlocker.configure(view) { _ in }
    }
    browser.loadCaptureScript = { [weak self] completion in
      guard let channel = self?.webviewChannel else {
        completion(nil)
        return
      }
      channel.invokeMethod("loadFilmotCaptureScript", arguments: nil) { result in
        completion(result as? String)
      }
    }
    browser.onFilmotCapture = { [weak self] payload in
      guard let self else { return }
      self.makeKeyAndOrderFront(nil)
      self.webviewChannel?.invokeMethod("filmotCapture", arguments: payload)
    }
    return browser
  }()

  @discardableResult
  func openBrowser(_ url: URL) -> Bool { browserWindows.open(url) }
  /// The window is fullscreen because a page asked, not because the user did.
  private var windowFullscreenIsOurs = false
  private var pageWantsFullscreen = false
  /// The window is animating in or out; a toggle now would be dropped.
  private var fullscreenTransitioning = false
  /// The transition under way was started here, not by the user.
  private var toggledByUs = false

  private func setPageFullscreen(_ on: Bool) {
    pageWantsFullscreen = on
    if !fullscreenTransitioning { convergeWindowFullscreen() }
  }

  /// Moves the window toward what the page wants. Re-run when a transition
  /// ends, so a request that arrived mid-animation still lands.
  private func convergeWindowFullscreen() {
    let isFullscreen = styleMask.contains(.fullScreen)
    if pageWantsFullscreen, !isFullscreen {
      windowFullscreenIsOurs = true
      toggledByUs = true
      toggleFullScreen(nil)
    } else if !pageWantsFullscreen, isFullscreen, windowFullscreenIsOurs {
      windowFullscreenIsOurs = false
      toggledByUs = true
      toggleFullScreen(nil)
    }
  }
}

/// WKWebView does not use Android's shouldInterceptRequest client. Install
/// compiled WebKit rules before navigation, on every browser and dialog view.
/// Own only our list; Flutter's user scripts and other rule lists stay intact.
final class MacAdBlocker {
  static let builtInHosts: Set<String> = [
    "googlesyndication.com", "doubleclick.net", "googleadservices.com",
    "adservice.google.com", "adservice.google.co.uk", "adnxs.com",
    "advertising.com", "amazon-adsystem.com", "ads.yahoo.com", "taboola.com",
    "outbrain.com", "moatads.com", "adsafeprotected.com", "scorecardresearch.com",
    "static.ads-twitter.com", "ads.twitter.com", "ads.linkedin.com",
    "googletagservices.com", "criteo.com", "rubiconproject.com", "openx.net",
    "pubmatic.com", "contextweb.com", "bidswitch.net", "casalemedia.com",
  ]
  private let views = NSHashTable<WKWebView>.weakObjects()
  private let defaults: UserDefaults
  private let store: WKContentRuleListStore
  private let identifier: String
  private var customHosts: Set<String>
  private var enabled = true
  private var rules: WKContentRuleList?
  private var compiling = false
  private var initialized = false
  private var braveActive = false
  private var revision = 0
  private var ready: [(Error?) -> Void] = []
  private static let hostsKey = "cupitor.adblock.customHosts"

  init(defaults: UserDefaults = .standard, store: WKContentRuleListStore = .default(),
       identifier: String = "cupitor-ad-hosts") {
    self.defaults = defaults
    self.store = store
    self.identifier = identifier
    customHosts = Set((defaults.stringArray(forKey: Self.hostsKey) ?? []).compactMap(Self.host))
  }

  static func host(_ input: String) -> String? {
    let host = input.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    // Accept a DNS hostname, never a URL/regex: a pasted path or metacharacter
    // must not turn a custom rule into a block on unrelated sites.
    guard host.utf8.count <= 253, host.contains("."),
      host.split(separator: ".", omittingEmptySubsequences: false).allSatisfy({ label in
        !label.isEmpty && label.utf8.count <= 63 && label.first != "-" && label.last != "-" &&
          label.utf8.allSatisfy { (97...122).contains($0) || (48...57).contains($0) || $0 == 45 }
      }) else { return nil }
    return host
  }

  static func encodedRules(hosts: Set<String>) -> String {
    let list: [[String: Any]] = hosts.sorted().map { host in
      // Anchor at the hostname boundary, including subdomains, without
      // matching good.example/?next=doubleclick.net or doubleclick.net.evil.
      ["trigger": ["url-filter": "^https?://([^/:]+\\.)?" +
        host.replacingOccurrences(of: ".", with: "\\.") + "(:[0-9]+)?/"],
       "action": ["type": "block"]]
    }
    return String(data: try! JSONSerialization.data(withJSONObject: list), encoding: .utf8)!
  }

  func configure(_ webView: WKWebView, completion: @escaping (Error?) -> Void) {
    views.add(webView)
    if initialized {
      apply(to: webView)
      completion(nil)
    } else {
      ready.append(completion)
      compile()
    }
  }

  private func apply(to view: WKWebView) {
    guard let rules = rules else { return }
    let content = view.configuration.userContentController
    content.remove(rules)
    if enabled { content.add(rules) }
  }

  private func compile() {
    guard !compiling else { return }
    compiling = true
    let current = revision
    let hosts = braveActive ? customHosts : Self.builtInHosts.union(customHosts)
    if hosts.isEmpty {
      if let rules { for view in views.allObjects { view.configuration.userContentController.remove(rules) } }
      rules = nil
      initialized = true
      compiling = false
      let callbacks = ready
      ready.removeAll()
      for callback in callbacks { callback(nil) }
      return
    }
    let json = Self.encodedRules(hosts: hosts)
    store.compileContentRuleList(forIdentifier: identifier, encodedContentRuleList: json) {
      [weak self] compiled, error in
      guard let self = self else { return }
      self.compiling = false
      // A host change during compilation must not install stale rules or
      // release a waiting first navigation with an incomplete host list.
      if self.revision != current { self.compile(); return }
      if let compiled = compiled {
        for view in self.views.allObjects {
          if let old = self.rules { view.configuration.userContentController.remove(old) }
        }
        self.rules = compiled
        self.initialized = true
        for view in self.views.allObjects { self.apply(to: view) }
      }
      let callbacks = self.ready
      self.ready.removeAll()
      for callback in callbacks { callback(error) }
    }
  }

  func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    let args = call.arguments as? [String: Any] ?? [:]
    switch call.method {
    case "getCustomHosts": result(customHosts.sorted())
    case "setEnabled":
      enabled = args["enabled"] as? Bool ?? true
      BraveMacAdblock.shared.setEnabled(enabled)
      for view in views.allObjects { apply(to: view) }
      result(nil)
    case "addHost", "removeHost":
      guard let raw = args["host"] as? String, let host = Self.host(raw) else {
        result(FlutterError(code: "BAD_ARG", message: "Enter a hostname such as ads.example.com", details: nil))
        return
      }
      let changed: Bool
      if call.method == "addHost" {
        changed = !Self.builtInHosts.contains(host) && customHosts.insert(host).inserted
      } else {
        changed = customHosts.remove(host) != nil
      }
      guard changed else { result(false); return }
      defaults.set(customHosts.sorted(), forKey: Self.hostsKey)
      revision += 1
      ready.append { error in
        if let error = error {
          result(FlutterError(code: "adblock_rules", message: error.localizedDescription, details: nil))
        } else { result(true) }
      }
      compile()
    case "attach":
      if initialized { result(nil) } else {
        ready.append { error in
          if let error = error {
            result(FlutterError(code: "adblock_rules", message: error.localizedDescription, details: nil))
          } else { result(nil) }
        }
        compile()
      }
    default: result(FlutterMethodNotImplemented)
    }
  }

  func activateBrave(completion: @escaping (Error?) -> Void) {
    // Keep explicit user hosts, but let Brave's maintained network exceptions
    // supersede the legacy built-in host list.
    braveActive = true
    revision += 1
    ready.append(completion)
    compile()
  }
}

/// Install in the page world at document start, including cross-origin
/// YouTube frames. Keep other user scripts (notably Flutter's JS channels)
/// when refreshing our remote source. Weak references avoid retaining dialogs.
final class FrameScriptInstaller {
  private let views = NSHashTable<WKWebView>.weakObjects()
  private var source: String?

  func configure(_ webView: WKWebView) {
    views.add(webView)
    if let source = source { install(source, replacing: nil, on: webView) }
  }

  func setSource(_ script: String) {
    guard script != source else { return }
    let old = source
    source = script
    for webView in views.allObjects { install(script, replacing: old, on: webView) }
  }

  private func install(_ script: String, replacing old: String?, on webView: WKWebView) {
    let content = webView.configuration.userContentController
    if content.userScripts.contains(where: { $0.source == script }) { return }
    if let old = old, content.userScripts.contains(where: { $0.source == old }) {
      let retained = content.userScripts.filter { $0.source != old }
      content.removeAllUserScripts()
      for item in retained { content.addUserScript(item) }
    }
    content.addUserScript(WKUserScript(source: script,
      injectionTime: .atDocumentStart, forMainFrameOnly: false))
  }
}

/// Adapts the study page's existing WordMapsHost bridge to macOS file panels.
@MainActor
final class WordMapsFileBridge: NSObject, WKScriptMessageHandlerWithReply {
  private static let channel = "WordMapsHost"
  private static let maxImportBytes = 2_000_000
  private let page: URL

  private init(page: URL) {
    self.page = page
  }

  static func install(on webView: WKWebView, page: URL) {
    let content = webView.configuration.userContentController
    content.addScriptMessageHandler(Self(page: page), contentWorld: .page, name: channel)
    // The reply stays in the originating document even if the study view navigates.
    content.addUserScript(WKUserScript(source: #"""
      window.WordMapsHost = {
        async postMessage(message) {
          const { id, type } = JSON.parse(message);
          try {
            const text = await window.webkit.messageHandlers.WordMapsHost.postMessage(message);
            window.wordMapsHostReply?.(id, text);
          } catch (error) {
            window.wordMapsHostReply?.(id, null);
            window.alert(`Could not ${type} the word map. ${error.message}`);
          }
        },
      };
      """#, injectionTime: .atDocumentStart, forMainFrameOnly: true))
  }

  func userContentController(
    _ userContentController: WKUserContentController,
    didReceive message: WKScriptMessage,
    replyHandler: @escaping @MainActor @Sendable (Any?, String?) -> Void
  ) {
    guard message.frameInfo.isMainFrame, let source = message.frameInfo.request.url,
      source.scheme == page.scheme, source.host == page.host, source.port == page.port,
      source.path == page.path, let window = message.webView?.window else {
      replyHandler(nil, "The Word Maps page must be open.")
      return
    }
    guard window.attachedSheet == nil else {
      replyHandler(NSNull(), nil)
      return
    }
    guard let body = message.body as? String,
      let request = (try? JSONSerialization.jsonObject(with: Data(body.utf8))) as? [String: Any],
      let action = request["type"] as? String else {
      replyHandler(nil, "Invalid word map request.")
      return
    }

    let panel: NSSavePanel
    let exportData: Data?
    switch action {
    case "import":
      panel = NSOpenPanel()
      panel.title = "Import Word Map"
      exportData = nil
    case "export":
      guard let name = request["name"] as? String, let text = request["text"] as? String else {
        replyHandler(nil, "The word map filename or content is missing.")
        return
      }
      panel = NSSavePanel()
      panel.title = "Export Word Map"
      panel.nameFieldStringValue = URL(fileURLWithPath: name).lastPathComponent
      exportData = Data(text.utf8)
    default:
      replyHandler(nil, "Invalid word map action.")
      return
    }
    panel.allowedContentTypes = [.json]
    panel.beginSheetModal(for: window) { result in
      guard result == .OK, let url = panel.url else {
        replyHandler(NSNull(), nil)
        return
      }
      do {
        if let exportData = exportData {
          try exportData.write(to: url)
          replyHandler(NSNull(), nil)
        } else {
          replyHandler(try Self.readMap(at: url), nil)
        }
      } catch {
        replyHandler(nil, error.localizedDescription)
      }
    }
  }

  static func readMap(at url: URL) throws -> String {
    let file = try FileHandle(forReadingFrom: url)
    defer { try? file.close() }
    let data = try file.read(upToCount: maxImportBytes + 1) ?? Data()
    guard data.count <= maxImportBytes else { throw CocoaError(.fileReadTooLarge) }
    guard var text = String(data: data, encoding: .utf8) else {
      throw CocoaError(.fileReadInapplicableStringEncoding)
    }
    if text.unicodeScalars.first?.value == 0xFEFF { text.unicodeScalars.removeFirst() }
    return text
  }
}

/// Shows `alert()` / `confirm()` / `prompt()` as native alerts.
///
/// WKWebView shows nothing for these unless its UI delegate does, and the
/// plugin's delegate answers without asking: prompt() gets "" and confirm()
/// gets false. webview_flutter's Dart hook for prompt() can only return a
/// String, so Cancel could never reach the page as `null`. This sits in front
/// of the plugin's delegate, handles the three panels, and forwards every
/// other delegate call to it.
final class JSPanelUIDelegate: NSObject, WKUIDelegate {
  private static var key: UInt8 = 0
  private weak var inner: WKUIDelegate?

  private init(inner: WKUIDelegate?) {
    self.inner = inner
  }

  static func install(on webView: WKWebView, forwardingTo delegate: WKUIDelegate? = nil) {
    if webView.uiDelegate is JSPanelUIDelegate { return }
    let wrapper = JSPanelUIDelegate(inner: delegate ?? webView.uiDelegate)
    // uiDelegate is weak; the web view keeps the wrapper alive.
    objc_setAssociatedObject(webView, &key, wrapper, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
    webView.uiDelegate = wrapper
  }

  override func responds(to aSelector: Selector!) -> Bool {
    return super.responds(to: aSelector) || (inner?.responds(to: aSelector) ?? false)
  }

  override func forwardingTarget(for aSelector: Selector!) -> Any? {
    return inner?.responds(to: aSelector) == true ? inner : nil
  }

  func webView(
    _ webView: WKWebView, runJavaScriptAlertPanelWithMessage message: String,
    initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping () -> Void
  ) {
    let alert = NSAlert()
    alert.messageText = message
    alert.addButton(withTitle: "OK")
    present(alert, on: webView) { _ in completionHandler() }
  }

  func webView(
    _ webView: WKWebView, runJavaScriptConfirmPanelWithMessage message: String,
    initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping (Bool) -> Void
  ) {
    let alert = NSAlert()
    alert.messageText = message
    alert.addButton(withTitle: "OK")
    alert.addButton(withTitle: "Cancel")
    present(alert, on: webView) { completionHandler($0 == .alertFirstButtonReturn) }
  }

  func webView(
    _ webView: WKWebView, runJavaScriptTextInputPanelWithPrompt prompt: String,
    defaultText: String?, initiatedByFrame frame: WKFrameInfo,
    completionHandler: @escaping (String?) -> Void
  ) {
    if prompt == "__cupitor_brave_v1__" {
      let started = CACurrentMediaTime()
      let reply = BraveMacAdblock.shared.pageQuery(defaultText, frame: frame)
      if ResponsivenessProbe.enabled {
        ResponsivenessProbe.noteBraveQuery(CACurrentMediaTime() - started, frame: frame)
      }
      completionHandler(reply)
      return
    }
    let alert = NSAlert()
    alert.messageText = prompt
    alert.addButton(withTitle: "OK")
    alert.addButton(withTitle: "Cancel")
    let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 280, height: 24))
    field.stringValue = defaultText ?? ""
    alert.accessoryView = field
    alert.window.initialFirstResponder = field
    present(alert, on: webView) {
      completionHandler($0 == .alertFirstButtonReturn ? field.stringValue : nil)
    }
  }

  /// `<input type="file">`: WKWebView shows no file chooser unless its UI
  /// delegate does, and the plugin's delegate doesn't. Every page's file
  /// import (playlists, Ask AI, vocabulary, study calls, local subtitles)
  /// goes through here. The page checks the file type itself, as it does on
  /// Android, so every file is selectable.
  func webView(
    _ webView: WKWebView, runOpenPanelWith parameters: WKOpenPanelParameters,
    initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping ([URL]?) -> Void
  ) {
    let panel = Self.openPanel(
      multiple: parameters.allowsMultipleSelection, directories: parameters.allowsDirectories)
    let finish: (NSApplication.ModalResponse) -> Void = { response in
      completionHandler(response == .OK ? panel.urls : nil)
    }
    if let window = webView.window {
      panel.beginSheetModal(for: window, completionHandler: finish)
    } else {
      finish(panel.runModal())
    }
  }

  static func openPanel(multiple: Bool, directories: Bool) -> NSOpenPanel {
    let panel = NSOpenPanel()
    panel.canChooseFiles = true
    panel.canChooseDirectories = directories
    panel.allowsMultipleSelection = multiple
    return panel
  }

  private func present(
    _ alert: NSAlert, on webView: WKWebView,
    completion: @escaping (NSApplication.ModalResponse) -> Void
  ) {
    if let window = webView.window {
      alert.beginSheetModal(for: window, completionHandler: completion)
    } else {
      completion(alert.runModal())
    }
  }
}

/// Responsiveness diagnostics, off unless the "CupitorProbe" user default is
/// set (`defaults write <bundle id> CupitorProbe -bool true`). Logs main-thread
/// stalls, page stalls, click-to-response times, slow click handlers and
/// ad-block query costs to the system log as "[probe]" lines.
final class ResponsivenessProbe: NSObject, WKScriptMessageHandler {
  static let enabled = UserDefaults.standard.bool(forKey: "CupitorProbe")
  private static var installed = Set<ObjectIdentifier>()
  private static var braveCount = 0
  private static var braveSeconds = 0.0
  private static var braveMax = 0.0
  private static var lastTick = CACurrentMediaTime()
  private static var started = false

  static func noteBraveQuery(_ seconds: Double, frame: WKFrameInfo) {
    braveCount += 1
    braveSeconds += seconds
    braveMax = max(braveMax, seconds)
  }

  static func install(on webView: WKWebView) {
    startMainThreadMonitor()
    let content = webView.configuration.userContentController
    let key = ObjectIdentifier(content)
    guard !installed.contains(key) else { return }
    installed.insert(key)
    content.add(ResponsivenessProbe(), name: "cupitorProbe")
    content.addUserScript(WKUserScript(source: script, injectionTime: .atDocumentStart, forMainFrameOnly: true))
  }

  private static func startMainThreadMonitor() {
    guard !started else { return }
    started = true
    lastTick = CACurrentMediaTime()
    let timer = Timer(timeInterval: 0.05, repeats: true) { _ in
      let now = CACurrentMediaTime()
      let late = (now - lastTick - 0.05) * 1000
      if late > 150 { NSLog("[probe] main-thread stall %.0f ms", late) }
      lastTick = now
    }
    RunLoop.main.add(timer, forMode: .common)
    Timer.scheduledTimer(withTimeInterval: 5, repeats: true) { _ in
      if braveCount > 0 {
        NSLog("[probe] brave queries %d, total %.0f ms, max %.1f ms", braveCount, braveSeconds * 1000, braveMax * 1000)
        braveCount = 0; braveSeconds = 0; braveMax = 0
      }
    }
  }

  func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
    NSLog("[probe] page %@", String(describing: message.body))
  }

  private static let script = #"""
  (function () {
    if (window.__cupProbe) return; window.__cupProbe = true;
    var where = location.host + location.pathname;
    function send(text) { try { webkit.messageHandlers.cupitorProbe.postMessage(where + ' ' + text); } catch (_) {} }
    var t0 = performance.now();
    send('navigation start');
    document.addEventListener('DOMContentLoaded', function () { send('DOMContentLoaded ' + Math.round(performance.now() - t0) + ' ms'); });
    window.addEventListener('load', function () { send('load ' + Math.round(performance.now() - t0) + ' ms'); });
    var last = performance.now();
    setInterval(function () {
      var now = performance.now(), late = now - last - 50;
      if (late > 150) send('page stall ' + Math.round(late) + ' ms at ' + Math.round(now - t0) + ' ms');
      last = now;
    }, 50);
    // Time each click/key listener, and name the slowest ones.
    var add = EventTarget.prototype.addEventListener, remove = EventTarget.prototype.removeEventListener;
    var wrapped = new WeakMap();
    function label(fn, target, type) {
      var src = String(fn).replace(/\s+/g, ' ').slice(0, 90);
      var who = target === window ? 'window' : target === document ? 'document' : (target && (target.id || target.className || target.nodeName)) || '?';
      return type + '@' + String(who).slice(0, 30) + ' ' + (fn.name || '') + ' ' + src;
    }
    EventTarget.prototype.addEventListener = function (type, fn, opts) {
      if (typeof fn === 'function' && /^(click|pointerdown|pointerup|mousedown|mouseup|keydown|touchstart|touchend|focusin|input)$/.test(type)) {
        var self = this, w = wrapped.get(fn);
        if (!w) {
          w = function (e) {
            var s = performance.now();
            try { return fn.apply(this, arguments); }
            finally { var d = performance.now() - s; if (d > 30) send('slow listener ' + Math.round(d) + ' ms: ' + label(fn, self, type)); }
          };
          wrapped.set(fn, w);
        }
        return add.call(this, type, w, opts);
      }
      return add.call(this, type, fn, opts);
    };
    EventTarget.prototype.removeEventListener = function (type, fn, opts) {
      return remove.call(this, type, (typeof fn === 'function' && wrapped.get(fn)) || fn, opts);
    };
    // jQuery attaches one shared native handler; time each jQuery handler.
    function patchJq(jq) {
      if (!jq || !jq.event || jq.__cupProbe) return;
      jq.__cupProbe = true;
      var origAdd = jq.event.add;
      jq.event.add = function (elem, types, handler, data, selector) {
        if (typeof handler === 'function' && /click|pointer|mouse|key|touch|change|input/.test(types)) {
          var h = handler;
          if (!h.guid) h.guid = jq.guid++;
          var w = function () {
            var s = performance.now();
            try { return h.apply(this, arguments); }
            finally {
              var d = performance.now() - s;
              if (d > 30) send('slow jQuery ' + types + ' on ' + String(selector || (elem && (elem.id || elem.nodeName)) || '?').slice(0, 50) +
                ' ' + Math.round(d) + ' ms: ' + String(h).replace(/\s+/g, ' ').slice(0, 120));
            }
          };
          w.guid = h.guid;
          handler = w;
        }
        return origAdd.call(this, elem, types, handler, data, selector);
      };
    }
    var jqValue;
    try {
      Object.defineProperty(window, 'jQuery', { configurable: true,
        get: function () { return jqValue; },
        set: function (v) { jqValue = v; try { patchJq(v); } catch (_) {} } });
    } catch (_) {}
    // Input: how late the event reached the page, how long its handlers ran,
    // and when the next frame was drawn.
    ['pointerdown', 'click', 'keydown'].forEach(function (type) {
      window.addEventListener(type, function (e) {
        var start = performance.now(), queued = start - e.timeStamp;
        var target = e.target && (e.target.id || e.target.className || e.target.tagName);
        setTimeout(function () {}, 0);
        var handlersDone = null;
        window.addEventListener(type, function done() { handlersDone = performance.now(); }, { once: true });
        requestAnimationFrame(function () {
          var painted = performance.now();
          var handlers = handlersDone ? handlersDone - start : -1;
          if (queued > 50 || handlers > 50 || painted - start > 100) {
            send(type + ' on ' + String(target).slice(0, 40) + ': reached page after ' + Math.round(queued) +
              ' ms, handlers ' + Math.round(handlers) + ' ms, next frame after ' + Math.round(painted - start) + ' ms');
          }
        });
      }, true);
    });
  })();
  """#
}
