// Browser Choice — choose a browser AND a profile each time you click a link.
import Cocoa
import SwiftUI
import UniformTypeIdentifiers

// MARK: - Models

enum BrowserKind: String, Codable { case chromium, firefox, plain }

struct Target: Codable, Hashable {
    var bundleID: String
    var profile: String?          // Chromium: profile folder ("Profile 1"). Firefox: profile name.
    var key: String { bundleID + "|" + (profile ?? "") }
}

struct Choice: Identifiable, Hashable {
    let target: Target
    let browserName: String
    let profileName: String?
    let detail: String?           // account e-mail, if known
    let appURL: URL
    let kind: BrowserKind
    var color: NSColor? = nil     // profile color set in the browser, if known
    var id: String { target.key }
    var title: String { profileName.map { "\(browserName) — \($0)" } ?? browserName }
}

struct Rule: Codable, Identifiable, Hashable {
    var id = UUID()
    var domain: String
    var target: Target
}

struct Config: Codable {
    var rules: [Rule] = []
    var defaultTarget: Target? = nil   // nil = always ask
    var hidden: [String] = []          // Target keys hidden from the picker (known browsers)
    var shownExtra: [String] = []      // Target keys of non-browser apps the user chose to show
    var order: [String] = []           // Target keys in the order chosen by the user
    var pickerAtCenter = true          // true = middle of the screen, false = next to the mouse

    init() {}
    init(from d: Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self)
        rules = try c.decodeIfPresent([Rule].self, forKey: .rules) ?? []
        defaultTarget = try c.decodeIfPresent(Target.self, forKey: .defaultTarget)
        hidden = try c.decodeIfPresent([String].self, forKey: .hidden) ?? []
        shownExtra = try c.decodeIfPresent([String].self, forKey: .shownExtra) ?? []
        order = try c.decodeIfPresent([String].self, forKey: .order) ?? []
        pickerAtCenter = try c.decodeIfPresent(Bool.self, forKey: .pickerAtCenter) ?? true
    }
}

// MARK: - Config storage

final class Store: ObservableObject {
    static let shared = Store()
    @Published var config = Config() { didSet { save() } }
    @Published var choices: [Choice] = []

    private let fileURL: URL = {
        let dir = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/BrowserChoice", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("config.json")
    }()

    init() {
        if let data = try? Data(contentsOf: fileURL),
           let c = try? JSONDecoder().decode(Config.self, from: data) { config = c }
        refresh()
    }

    func save() {
        let enc = JSONEncoder(); enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        if let data = try? enc.encode(config) { try? data.write(to: fileURL) }
    }

    @Published var blocked: [String] = []
    func refresh() { choices = Discovery.all(); blocked = Discovery.blocked }

    func isVisible(_ c: Choice) -> Bool {
        Discovery.knownBrowsers.contains(c.target.bundleID)
            ? !config.hidden.contains(c.id)
            : config.shownExtra.contains(c.id)
    }
    func setVisible(_ c: Choice, _ on: Bool) {
        config.hidden.removeAll { $0 == c.id }
        config.shownExtra.removeAll { $0 == c.id }
        if Discovery.knownBrowsers.contains(c.target.bundleID) {
            if !on { config.hidden.append(c.id) }
        } else if on { config.shownExtra.append(c.id) }
    }
    var browserGroups: [String] {
        var ids: [String] = []
        for c in choices where !ids.contains(c.target.bundleID) { ids.append(c.target.bundleID) }
        return ids.sorted { (Discovery.knownBrowsers.contains($0) ? 0 : 1) < (Discovery.knownBrowsers.contains($1) ? 0 : 1) }
    }
    /// All choices, in the order the user chose. New profiles go at the end.
    var orderedChoices: [Choice] {
        var idx: [String: Int] = [:]
        for (i, k) in config.order.enumerated() where idx[k] == nil { idx[k] = i }
        return choices.enumerated().sorted { a, b in
            let ia = idx[a.element.id] ?? Int.max, ib = idx[b.element.id] ?? Int.max
            return ia != ib ? ia < ib : a.offset < b.offset
        }.map(\.element)
    }
    var visibleChoices: [Choice] { orderedChoices.filter(isVisible) }

    func move(_ c: Choice, to newIndex: Int) {
        var list = visibleChoices.map(\.id)
        guard let i = list.firstIndex(of: c.id), list.indices.contains(newIndex), i != newIndex else { return }
        list.remove(at: i)
        list.insert(c.id, at: newIndex)
        config.order = list + orderedChoices.map(\.id).filter { !list.contains($0) }
    }

    func choice(for t: Target) -> Choice? { choices.first { $0.target == t } }

    func rule(for url: URL) -> Rule? {
        guard let host = url.host?.lowercased() else { return nil }
        // Longest matching domain wins (mail.google.com beats google.com).
        return config.rules
            .filter { host == $0.domain || host.hasSuffix("." + $0.domain) }
            .max { $0.domain.count < $1.domain.count }
    }

    func addRule(domain: String, target: Target) {
        let d = Store.cleanDomain(domain)
        guard !d.isEmpty else { return }
        config.rules.removeAll { $0.domain == d }
        config.rules.append(Rule(domain: d, target: target))
        config.rules.sort { $0.domain < $1.domain }
    }

    static func cleanDomain(_ s: String) -> String {
        var d = s.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if let u = URL(string: d), let h = u.host { d = h }
        if d.hasPrefix("www.") { d.removeFirst(4) }
        return d
    }
}

// MARK: - Browser and profile discovery

enum Discovery {
    /// Chromium browsers: bundle ID -> possible data folders in ~/Library/Application Support
    static let chromiumDirs: [String: [String]] = [
        "com.google.Chrome": ["Google/Chrome"],
        "com.google.Chrome.beta": ["Google/Chrome Beta"],
        "com.google.Chrome.canary": ["Google/Chrome Canary"],
        "com.brave.Browser": ["BraveSoftware/Brave-Browser"],
        "com.microsoft.edgemac": ["Microsoft Edge"],
        "com.vivaldi.Vivaldi": ["Vivaldi"],
        "company.thebrowser.Browser": ["Arc/User Data"],
        "org.chromium.Chromium": ["Chromium"],
        "ai.perplexity.comet": ["Comet", "Perplexity/Comet"],
        "com.operasoftware.Opera": ["com.operasoftware.Opera"],
    ]
    static let firefoxDirs: [String: String] = [
        "org.mozilla.firefox": "Firefox",
        "org.mozilla.firefoxdeveloperedition": "Firefox",
        "app.zen-browser.zen": "zen",
    ]

    /// Real web browsers. Other apps that can open links stay hidden until you turn them on.
    static let knownBrowsers: Set<String> = Set(chromiumDirs.keys).union(firefoxDirs.keys).union([
        "com.apple.Safari", "com.apple.SafariTechnologyPreview", "com.kagi.kagimacOS",
        "company.thebrowser.dia", "com.duckduckgo.macos.browser", "org.torproject.torbrowser",
        "com.sigmaos.sigmaos.macos", "net.imput.helium", "org.mozilla.librewolf",
    ])

    static var support: URL {
        FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support")
    }

    /// Browsers whose profile file exists but macOS refused to let us read.
    static var blocked: [String] = []

    static func readBlocked(_ url: URL) -> Data? {
        do { return try Data(contentsOf: url) } catch {
            let code = (error as NSError).code
            if code == NSFileReadNoPermissionError { blocked.append(url.path) }
            return nil
        }
    }

    static func all() -> [Choice] {
        blocked = []
        let me = Bundle.main.bundleIdentifier
        let https = NSWorkspace.shared.urlsForApplications(toOpen: URL(string: "https://example.com")!)
        let http = Set(NSWorkspace.shared.urlsForApplications(toOpen: URL(string: "http://example.com")!)
            .compactMap { Bundle(url: $0)?.bundleIdentifier })
        var seen = Set<String>()
        var out: [Choice] = []

        for appURL in https {
            guard let b = Bundle(url: appURL), let id = b.bundleIdentifier,
                  id != me, http.contains(id), !seen.contains(id),
                  !id.hasPrefix("com.parallels.") else { continue }
            seen.insert(id)
            let name = FileManager.default.displayName(atPath: appURL.path)
                .replacingOccurrences(of: ".app", with: "")

            if let dirs = chromiumDirs[id] {
                let profiles = dirs.lazy.map { chromiumProfiles(dir: $0) }.first { !$0.isEmpty } ?? []
                if profiles.isEmpty {
                    out.append(Choice(target: Target(bundleID: id), browserName: name, profileName: nil,
                                      detail: nil, appURL: appURL, kind: .plain))
                }
                for p in profiles {
                    out.append(Choice(target: Target(bundleID: id, profile: p.dir), browserName: name,
                                      profileName: p.name, detail: p.email, appURL: appURL, kind: .chromium,
                                      color: p.color))
                }
            } else if let dir = firefoxDirs[id], case let profiles = firefoxProfiles(dir: dir), !profiles.isEmpty {
                for p in profiles {
                    out.append(Choice(target: Target(bundleID: id, profile: p), browserName: name,
                                      profileName: p, detail: nil, appURL: appURL, kind: .firefox))
                }
            } else {
                out.append(Choice(target: Target(bundleID: id), browserName: name, profileName: nil,
                                  detail: nil, appURL: appURL, kind: .plain))
            }
        }
        return out.sorted { ($0.browserName, $0.profileName ?? "") < ($1.browserName, $1.profileName ?? "") }
    }

    static func chromiumProfiles(dir: String) -> [(dir: String, name: String, email: String?, color: NSColor?)] {
        let file = support.appendingPathComponent(dir).appendingPathComponent("Local State")
        guard let data = readBlocked(file),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let profile = json["profile"] as? [String: Any],
              let cache = profile["info_cache"] as? [String: [String: Any]] else { return [] }
        var order = (profile["profiles_order"] as? [String]) ?? []
        for k in cache.keys.sorted() where !order.contains(k) { order.append(k) }
        return order.compactMap { key in
            guard let info = cache[key] else { return nil }
            let name = (info["name"] as? String) ?? key
            let email = (info["user_name"] as? String).flatMap { $0.isEmpty ? nil : $0 }
            var color: NSColor? = nil
            if let n = (info["profile_highlight_color"] ?? info["default_avatar_fill_color"]) as? Int {
                let v = UInt32(truncatingIfNeeded: n)   // ARGB
                color = NSColor(srgbRed: CGFloat((v >> 16) & 0xff) / 255, green: CGFloat((v >> 8) & 0xff) / 255,
                                blue: CGFloat(v & 0xff) / 255, alpha: 1)
            }
            return (key, name, email, color)
        }
    }

    static func firefoxProfiles(dir: String) -> [String] {
        let file = support.appendingPathComponent(dir).appendingPathComponent("profiles.ini")
        guard let data = readBlocked(file), let text = String(data: data, encoding: .utf8) else { return [] }
        var names: [String] = []
        var inProfile = false
        for raw in text.components(separatedBy: .newlines) {
            let line = raw.trimmingCharacters(in: .whitespaces)
            if line.hasPrefix("[") { inProfile = line.hasPrefix("[Profile"); continue }
            if inProfile, line.hasPrefix("Name=") { names.append(String(line.dropFirst(5))) }
        }
        return names
    }
}

// MARK: - Opening a link

enum Opener {
    static func open(_ url: URL, with c: Choice) {
        switch (c.kind, c.target.profile) {
        case (.chromium, let p?):
            run(["-na", c.appURL.path, "--args", "--profile-directory=\(p)", url.absoluteString])
        case (.firefox, let p?):
            run(["-na", c.appURL.path, "--args", "-P", p, "-new-tab", url.absoluteString])
        default:
            NSWorkspace.shared.open([url], withApplicationAt: c.appURL,
                                    configuration: NSWorkspace.OpenConfiguration())
        }
    }

    private static func run(_ args: [String]) {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/open")
        p.arguments = args
        try? p.run()
    }
}

// MARK: - Shared look

enum Icons {
    private static var cache: [String: NSImage] = [:]
    static func app(_ url: URL) -> NSImage {
        if let i = cache[url.path] { return i }
        let i = NSWorkspace.shared.icon(forFile: url.path)
        cache[url.path] = i
        return i
    }
}

extension Choice {
    /// Stable color for the profile badge: the browser's own profile color, or one picked from the name.
    var badgeColor: Color {
        // Use the browser's color only if it is colorful enough (not near black, white or grey).
        if let c = color?.usingColorSpace(.sRGB), c.saturationComponent > 0.25,
           (0.25...0.95).contains(c.brightnessComponent) { return Color(nsColor: c) }
        let palette: [Color] = [.blue, .purple, .pink, .orange, .teal, .indigo, .green, .red, .mint, .cyan]
        let seed = (profileName ?? browserName).unicodeScalars.reduce(5381) { ($0 &* 33 &+ Int($1.value)) & 0x7fffffff }
        return palette[seed % palette.count]
    }
    var initial: String { String((profileName ?? browserName).trimmingCharacters(in: CharacterSet.alphanumerics.inverted).prefix(1)).uppercased() }
    var subtitle: String { profileName == nil ? "" : [browserName, detail].compactMap { $0 }.joined(separator: " · ") }
}

/// Browser icon with a small colored badge for the profile.
struct ProfileIcon: View {
    let choice: Choice
    var size: CGFloat = 32

    var body: some View {
        ZStack(alignment: .bottomTrailing) {
            Image(nsImage: Icons.app(choice.appURL)).resizable().interpolation(.high)
                .frame(width: size, height: size)
            if choice.profileName != nil {
                Text(choice.initial.isEmpty ? "•" : choice.initial)
                    .font(.system(size: size * 0.3, weight: .bold, design: .rounded))
                    .foregroundStyle(.white)
                    .frame(width: size * 0.5, height: size * 0.5)
                    .background(Circle().fill(choice.badgeColor.gradient))
                    .overlay(Circle().strokeBorder(.background, lineWidth: max(1, size * 0.05)))
                    .offset(x: size * 0.12, y: size * 0.08)
            }
        }
        .frame(width: size, height: size)
    }
}

/// Colored rounded square with a white symbol, like in System Settings.
struct SettingsIcon: View {
    let symbol: String
    let color: Color
    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: 12, weight: .semibold))
            .foregroundStyle(.white)
            .frame(width: 22, height: 22)
            .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(color.gradient))
    }
}

struct KeyCap: View {
    let text: String
    var highlighted = false
    var body: some View {
        Text(text)
            .font(.system(size: 11, weight: .medium, design: .rounded).monospacedDigit())
            .foregroundStyle(highlighted ? Color.white : Color.secondary)
            .padding(.horizontal, 6).frame(minWidth: 20, minHeight: 18)
            .background(RoundedRectangle(cornerRadius: 5, style: .continuous)
                .fill(highlighted ? Color.white.opacity(0.2) : Color.primary.opacity(0.08)))
    }
}

// MARK: - Picker window

/// French if the Mac is in French, English otherwise.
enum L {
    static let french = (Locale.preferredLanguages.first ?? "en").hasPrefix("fr")
    static func t(_ fr: String, _ en: String) -> String { french ? fr : en }
}

final class PickerModel: ObservableObject {
    let url: URL
    let choices: [Choice]
    @Published var selected = 0
    @Published var remember = false
    var finish: (Choice?) -> Void = { _ in }

    init(url: URL, choices: [Choice]) {
        self.url = url
        self.choices = choices
        if let d = Store.shared.config.defaultTarget,
           let i = choices.firstIndex(where: { $0.target == d }) { selected = i }
    }
    var domain: String { Store.cleanDomain(url.host ?? url.absoluteString) }
}

struct PickerView: View {
    @ObservedObject var model: PickerModel

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
            Divider().padding(.horizontal, 12)
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(spacing: 2) {
                        ForEach(Array(model.choices.enumerated()), id: \.element.id) { i, c in
                            row(c, index: i).id(i)
                        }
                    }
                    .padding(8)
                }
                .frame(maxHeight: 460)
                .onChange(of: model.selected) { _, v in proxy.scrollTo(v) }
            }
            Divider().padding(.horizontal, 12)
            footer
        }
        .frame(width: 460)
        .fixedSize(horizontal: false, vertical: true)
    }

    var header: some View {
        HStack(spacing: 12) {
            Image(systemName: "link")
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 36, height: 36)
                .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(Color.accentColor.gradient))
            VStack(alignment: .leading, spacing: 2) {
                Text(L.t("Ouvrir ce lien avec…", "Open this link with…"))
                    .font(.system(size: 17, weight: .semibold))
                (Text(model.domain.isEmpty ? "" : model.domain + "  ·  ").fontWeight(.medium)
                    + Text(model.url.absoluteString))
                    .font(.caption).foregroundStyle(.secondary)
                    .lineLimit(1).truncationMode(.middle)
            }
            Spacer(minLength: 0)
            Button {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(model.url.absoluteString, forType: .string)
                model.finish(nil)
            } label: { Image(systemName: "doc.on.doc").font(.system(size: 13)) }
            .buttonStyle(.borderless).foregroundStyle(.secondary).help(L.t("Copier le lien et fermer", "Copy the link and close"))
        }
        .padding(16)
    }

    var footer: some View {
        HStack(spacing: 10) {
            if model.url.host != nil {
                Toggle(isOn: $model.remember) {
                    Text(L.t("Toujours pour \(model.domain)", "Always for \(model.domain)"))
                        .font(.callout).lineLimit(1).truncationMode(.middle)
                }
                .toggleStyle(.checkbox)
            }
            Spacer()
            Text(L.t("Cliquez un profil ou tapez son numéro", "Click a profile or press its number")).lineLimit(1).fixedSize()
        }
        .font(.caption).foregroundStyle(.secondary)
        .padding(.horizontal, 16).padding(.vertical, 11)
    }

    func row(_ c: Choice, index i: Int) -> some View {
        let on = i == model.selected
        return HStack(spacing: 12) {
            ProfileIcon(choice: c, size: 34)
            VStack(alignment: .leading, spacing: 1) {
                Text(c.profileName ?? c.browserName)
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(on ? Color.white : Color.primary)
                if !c.subtitle.isEmpty {
                    Text(c.subtitle).font(.caption).lineLimit(1)
                        .foregroundStyle(on ? Color.white.opacity(0.8) : Color.secondary)
                }
            }
            Spacer()
            if i < 9 { KeyCap(text: "\(i + 1)", highlighted: on) }
        }
        .padding(.horizontal, 10).padding(.vertical, 7)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous)
            .fill(on ? Color.accentColor : Color.clear))
        .contentShape(Rectangle())
        .onHover { if $0 { model.selected = i } }
        .onTapGesture { model.finish(c) }
    }
}

final class KeyPanel: NSPanel {
    override var canBecomeKey: Bool { true }
}

final class PickerController: NSObject, NSWindowDelegate {
    private var panel: KeyPanel?
    private var monitor: Any?
    private var model: PickerModel?
    private var done = false

    func show(url: URL, choices: [Choice], onDone: @escaping () -> Void) {
        let model = PickerModel(url: url, choices: choices)
        self.model = model
        model.finish = { [weak self] choice in
            guard let self, !self.done else { return }
            self.done = true
            if let choice {
                if model.remember, model.url.host != nil {
                    Store.shared.addRule(domain: model.domain, target: choice.target)
                }
                Opener.open(model.url, with: choice)
            }
            self.close()
            onDone()
        }

        let host = NSHostingView(rootView: PickerView(model: model))
        let size = host.fittingSize
        let panel = KeyPanel(contentRect: NSRect(origin: .zero, size: size),
                             styleMask: [.borderless, .nonactivatingPanel],
                             backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.isMovableByWindowBackground = true
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]

        // Frosted glass with round corners and a thin edge, like Spotlight.
        let effect = NSVisualEffectView(frame: NSRect(origin: .zero, size: size))
        effect.material = .popover
        effect.blendingMode = .behindWindow
        effect.state = .active
        effect.wantsLayer = true
        effect.layer?.cornerRadius = 20
        effect.layer?.cornerCurve = .continuous
        effect.layer?.masksToBounds = true
        effect.layer?.borderWidth = 1
        effect.layer?.borderColor = NSColor.white.withAlphaComponent(0.12).cgColor
        host.translatesAutoresizingMaskIntoConstraints = false
        effect.addSubview(host)
        NSLayoutConstraint.activate([
            host.leadingAnchor.constraint(equalTo: effect.leadingAnchor),
            host.trailingAnchor.constraint(equalTo: effect.trailingAnchor),
            host.topAnchor.constraint(equalTo: effect.topAnchor),
            host.bottomAnchor.constraint(equalTo: effect.bottomAnchor),
        ])
        panel.contentView = effect
        panel.setContentSize(size)
        panel.delegate = self

        let mouse = NSEvent.mouseLocation
        let screen = NSScreen.screens.first { NSMouseInRect(mouse, $0.frame, false) } ?? NSScreen.main!
        let vf = screen.visibleFrame
        var origin = NSPoint(x: mouse.x - 40, y: mouse.y - size.height + 20)
        if Store.shared.config.pickerAtCenter {
            // Like Spotlight: centered, top edge about a quarter down the screen.
            origin = NSPoint(x: vf.midX - size.width / 2, y: vf.maxY - vf.height * 0.22 - size.height)
        }
        origin.x = min(max(origin.x, vf.minX + 8), vf.maxX - size.width - 8)
        origin.y = min(max(origin.y, vf.minY + 8), vf.maxY - size.height - 8)
        panel.setFrameOrigin(origin)

        self.panel = panel
        NSApp.activate(ignoringOtherApps: true)
        panel.alphaValue = 0
        panel.makeKeyAndOrderFront(nil)
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.12
            panel.animator().alphaValue = 1
        }

        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] e in
            guard let self, let m = self.model else { return e }
            switch e.keyCode {
            case 53: m.finish(nil); return nil                                  // Esc
            case 36, 76: if m.choices.indices.contains(m.selected) { m.finish(m.choices[m.selected]) }; return nil
            case 125: m.selected = min(m.selected + 1, m.choices.count - 1); return nil   // down
            case 126: m.selected = max(m.selected - 1, 0); return nil                     // up
            default:
                if let ch = e.charactersIgnoringModifiers, let n = Int(ch), n >= 1, n <= min(9, m.choices.count) {
                    m.finish(m.choices[n - 1]); return nil
                }
                if e.charactersIgnoringModifiers == "r" { m.remember.toggle(); return nil }
                return e
            }
        }
    }

    func windowDidResignKey(_ notification: Notification) { model?.finish(nil) }

    private func close() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        panel?.orderOut(nil)
        panel = nil
    }
}

// MARK: - Settings window (toolbar tabs, like Apple apps)

final class OrderDrag: ObservableObject {
    @Published var dragging: String?
}

/// Live reordering: the dragged row moves as soon as it passes over another row.
struct OrderDropDelegate: DropDelegate {
    let target: Choice
    let store: Store
    let drag: OrderDrag

    func dropEntered(info: DropInfo) {
        guard let id = drag.dragging, id != target.id,
              let moving = store.choices.first(where: { $0.id == id }),
              let to = store.visibleChoices.firstIndex(where: { $0.id == target.id }) else { return }
        withAnimation(.easeInOut(duration: 0.15)) { store.move(moving, to: to) }
    }
    func dropUpdated(info: DropInfo) -> DropProposal? { DropProposal(operation: .move) }
    func performDrop(info: DropInfo) -> Bool { drag.dragging = nil; return true }
    func dropExited(info: DropInfo) {}
}

final class SettingsModel: ObservableObject {
    @Published var newDomain = ""
    @Published var newTarget = ""
    @Published var isDefault = AppDelegate.isDefaultBrowser()
}

struct GeneralSettings: View {
    @ObservedObject var store = Store.shared
    @ObservedObject var ui = SettingsModel()

    var body: some View {
        Form {
            Section {
                HStack(spacing: 14) {
                    Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 56, height: 56)
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Browser Choice").font(.title2.weight(.semibold))
                        Text(L.t("Choisissez le navigateur et le profil à chaque lien.", "Choose the browser and profile for every link."))
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(.vertical, 4)
            }

            Section {
                HStack {
                    SettingsIcon(symbol: ui.isDefault ? "checkmark" : "exclamationmark", color: ui.isDefault ? .green : .orange)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(L.t("Navigateur par défaut", "Default browser"))
                        Text(ui.isDefault ? L.t("Browser Choice reçoit tous les liens.", "Browser Choice receives every link.") : L.t("Les liens ne passent pas encore par Browser Choice.", "Links do not go through Browser Choice yet."))
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    if !ui.isDefault {
                        Button(L.t("Définir par défaut", "Set as default")) {
                            AppDelegate.makeDefault { ui.isDefault = AppDelegate.isDefaultBrowser() }
                        }
                    }
                }
                Picker(selection: $store.config.pickerAtCenter) {
                    Text(L.t("Au centre de l’écran", "Center of the screen")).tag(true)
                    Text(L.t("Près de la souris", "Next to the pointer")).tag(false)
                } label: {
                    Label { Text(L.t("Position de la fenêtre", "Window position")) } icon: { SettingsIcon(symbol: "macwindow", color: .blue) }
                }
                Picker(selection: Binding(
                    get: { store.config.defaultTarget?.key ?? "" },
                    set: { k in store.config.defaultTarget = store.choices.first { $0.id == k }?.target })) {
                    Text(L.t("Toujours me demander", "Always ask me")).tag("")
                    Divider()
                    ForEach(store.orderedChoices) { Text(L.t("Ouvrir dans \($0.title)", "Open in \($0.title)")).tag($0.id) }
                } label: {
                    Label { Text(L.t("Sans règle pour le site", "When no site rule matches")) } icon: { SettingsIcon(symbol: "questionmark", color: .purple) }
                }
            }

            if !store.blocked.isEmpty {
                Section {
                    Label {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(L.t("Certains profils sont illisibles", "Some profiles cannot be read"))
                            Text(L.t("Donnez « Accès complet au disque » à Browser Choice, puis relancez l’app.", "Give Browser Choice “Full Disk Access”, then restart the app."))
                                .font(.caption).foregroundStyle(.secondary)
                        }
                    } icon: { SettingsIcon(symbol: "lock.fill", color: .red) }
                    Button(L.t("Ouvrir Accès complet au disque…", "Open Full Disk Access…")) {
                        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles")!)
                    }
                }
            }

            Section(L.t("Raccourcis", "Shortcuts")) {
                shortcut("option", .gray, L.t("Maintenir ⌥ en cliquant un lien", "Hold ⌥ when you click a link"), L.t("Affiche le choix, même avec une règle.", "Shows the choice, even with a rule."))
                shortcut("number", .teal, L.t("Touches 1 à 9", "Keys 1 to 9"), L.t("Ouvre directement le profil.", "Opens the profile directly."))
                shortcut("pin.fill", .pink, L.t("Touche R", "Key R"), L.t("Retient le choix pour ce site.", "Remembers the choice for this site."))
            }
        }
        .formStyle(.grouped)
        .frame(width: 620, height: 520)
        .onAppear { store.refresh(); ui.isDefault = AppDelegate.isDefaultBrowser() }
    }

    func shortcut(_ symbol: String, _ color: Color, _ title: String, _ detail: String) -> some View {
        Label {
            VStack(alignment: .leading, spacing: 1) {
                Text(title)
                Text(detail).font(.caption).foregroundStyle(.secondary)
            }
        } icon: { SettingsIcon(symbol: symbol, color: color) }
    }
}

struct ProfilesSettings: View {
    @ObservedObject var store = Store.shared
    @ObservedObject var drag = OrderDrag()

    var body: some View {
        Form {
            Section {
                let list = store.visibleChoices
                ForEach(Array(list.enumerated()), id: \.element.id) { i, c in
                    HStack(spacing: 10) {
                        Image(systemName: "line.3.horizontal").foregroundStyle(.tertiary)
                        ProfileIcon(choice: c, size: 26)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(c.profileName ?? c.browserName)
                            if !c.subtitle.isEmpty {
                                Text(c.subtitle).font(.caption).foregroundStyle(.secondary)
                            }
                        }
                        Spacer()
                        if i < 9 { KeyCap(text: "\(i + 1)") }
                        Button { store.move(c, to: 0) } label: { Image(systemName: "arrow.up.to.line") }
                            .help(L.t("Mettre en premier", "Move to top")).disabled(i == 0)
                    }
                    .buttonStyle(.borderless)
                    .contentShape(Rectangle())
                    .onDrag {
                        drag.dragging = c.id
                        return NSItemProvider(object: c.id as NSString)
                    }
                    .onDrop(of: [UTType.plainText], delegate: OrderDropDelegate(target: c, store: store, drag: drag))
                }
                if list.isEmpty {
                    Text(L.t("Aucun profil affiché. Activez-en un ci-dessous.", "No profile is shown. Turn one on below.")).foregroundStyle(.secondary)
                }
            } header: {
                HStack {
                    Text(L.t("Ordre dans la fenêtre de choix", "Order in the choice window"))
                    Spacer()
                    Button(L.t("Ordre alphabétique", "Alphabetical order")) { store.config.order = [] }
                        .buttonStyle(.link).font(.caption).disabled(store.config.order.isEmpty)
                }
            } footer: {
                Text(L.t("Glissez une ligne pour la déplacer.", "Drag a row to move it.")).font(.caption).foregroundStyle(.secondary)
            }

            ForEach(store.browserGroups, id: \.self) { bundleID in
                let items = store.choices.filter { $0.target.bundleID == bundleID }
                let shown = items.filter(store.isVisible).count
                Section {
                    ForEach(items) { c in
                        Toggle(isOn: Binding(get: { store.isVisible(c) }, set: { store.setVisible(c, $0) })) {
                            HStack(spacing: 10) {
                                if c.profileName != nil {
                                    Text(c.initial.isEmpty ? "•" : c.initial)
                                        .font(.system(size: 11, weight: .bold, design: .rounded))
                                        .foregroundStyle(.white)
                                        .frame(width: 22, height: 22)
                                        .background(Circle().fill(c.badgeColor.gradient))
                                }
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(c.profileName ?? L.t("Afficher dans la fenêtre de choix", "Show in the choice window"))
                                    if let d = c.detail { Text(d).foregroundStyle(.secondary).font(.caption) }
                                }
                            }
                        }
                    }
                } header: {
                    HStack(spacing: 8) {
                        Image(nsImage: Icons.app(items[0].appURL)).resizable().frame(width: 20, height: 20)
                        Text(items[0].browserName)
                        Text(L.t("\(shown) sur \(items.count)", "\(shown) of \(items.count)")).foregroundStyle(.secondary).font(.caption)
                        Spacer()
                        if items.count > 1 {
                            Button(L.t("Tout afficher", "Show all")) { items.forEach { store.setVisible($0, true) } }
                                .buttonStyle(.link).font(.caption)
                            Button(L.t("Tout masquer", "Hide all")) { items.forEach { store.setVisible($0, false) } }
                                .buttonStyle(.link).font(.caption)
                        }
                    }
                }
            }

            Section {
                Button(L.t("Actualiser la liste des profils", "Refresh the profile list")) { store.refresh() }
            }
        }
        .formStyle(.grouped)
        .frame(width: 620, height: 680)
        .onAppear { store.refresh() }
    }
}

struct RulesSettings: View {
    @ObservedObject var store = Store.shared
    @ObservedObject var ui = SettingsModel()

    var body: some View {
        Form {
            Section {
                if store.config.rules.isEmpty {
                    VStack(spacing: 8) {
                        Image(systemName: "signpost.right.and.left").font(.system(size: 30)).foregroundStyle(.tertiary)
                        Text(L.t("Aucune règle", "No rules")).font(.headline)
                        Text(L.t("Cochez « Toujours ouvrir… » dans la fenêtre de choix, ou ajoutez une règle ci-dessous.", "Tick “Always for…” in the choice window, or add a rule below."))
                            .font(.callout).foregroundStyle(.secondary).multilineTextAlignment(.center)
                    }
                    .frame(maxWidth: .infinity).padding(.vertical, 16)
                }
                ForEach(store.config.rules) { r in
                    HStack(spacing: 10) {
                        Image(systemName: "globe").foregroundStyle(.secondary)
                        Text(r.domain).font(.body.weight(.medium))
                        Image(systemName: "arrow.right").foregroundStyle(.tertiary)
                        if let c = store.choice(for: r.target) {
                            ProfileIcon(choice: c, size: 20)
                            Text(c.profileName ?? c.browserName)
                            if c.profileName != nil { Text(c.browserName).font(.caption).foregroundStyle(.secondary) }
                        } else {
                            Text(L.t("Profil introuvable", "Profile not found")).foregroundStyle(.red)
                        }
                        Spacer()
                        Button(role: .destructive) {
                            store.config.rules.removeAll { $0.id == r.id }
                        } label: { Image(systemName: "minus.circle.fill").foregroundStyle(.red) }
                        .buttonStyle(.borderless).help(L.t("Supprimer la règle", "Delete the rule"))
                    }
                }
            } header: {
                Text(L.t("Sites ouverts automatiquement", "Sites opened automatically"))
            } footer: {
                Text(L.t("Une règle pour google.com vaut aussi pour mail.google.com. La plus précise gagne.", "A rule for google.com also applies to mail.google.com. The most precise rule wins."))
                    .font(.caption).foregroundStyle(.secondary)
            }

            Section(L.t("Nouvelle règle", "New rule")) {
                TextField(L.t("Site", "Site"), text: $ui.newDomain, prompt: Text(L.t("exemple.com", "example.com")))
                Picker(L.t("Ouvrir dans", "Open in"), selection: $ui.newTarget) {
                    Text(L.t("Choisir…", "Choose…")).tag("")
                    ForEach(store.orderedChoices) { Text($0.title).tag($0.id) }
                }
                HStack {
                    Spacer()
                    Button(L.t("Ajouter la règle", "Add rule")) {
                        if let c = store.choices.first(where: { $0.id == ui.newTarget }) {
                            store.addRule(domain: ui.newDomain, target: c.target)
                            ui.newDomain = ""; ui.newTarget = ""
                        }
                    }
                    .keyboardShortcut(.defaultAction)
                    .disabled(ui.newDomain.isEmpty || ui.newTarget.isEmpty)
                }
            }
        }
        .formStyle(.grouped)
        .frame(width: 620, height: 470)
    }
}

enum SettingsWindow {
    static func make() -> NSWindow {
        let tabs = NSTabViewController()
        tabs.tabStyle = .toolbar
        func item<V: View>(_ view: V, _ label: String, _ symbol: String) -> NSTabViewItem {
            let vc = NSHostingController(rootView: view)
            vc.sizingOptions = [.preferredContentSize]
            let it = NSTabViewItem(viewController: vc)
            it.label = label
            it.image = NSImage(systemSymbolName: symbol, accessibilityDescription: label)
            return it
        }
        tabs.addTabViewItem(item(GeneralSettings(), L.t("Général", "General"), "gearshape"))
        tabs.addTabViewItem(item(ProfilesSettings(), L.t("Profils", "Profiles"), "person.2.crop.square.stack"))
        tabs.addTabViewItem(item(RulesSettings(), L.t("Règles", "Rules"), "signpost.right.and.left"))
        let w = NSWindow(contentViewController: tabs)
        w.styleMask = [.titled, .closable, .miniaturizable]
        w.toolbarStyle = .preference
        w.isReleasedWhenClosed = false
        w.center()
        return w
    }
}

// MARK: - App

final class AppDelegate: NSObject, NSApplicationDelegate {
    private var statusItem: NSStatusItem!
    private var settingsWindow: NSWindow?
    private var pickers: [PickerController] = []
    private var queue: [URL] = []

    func applicationDidFinishLaunching(_ n: Notification) {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        statusItem.button?.image = NSImage(systemSymbolName: "arrow.triangle.branch", accessibilityDescription: "Browser Choice")
        let menu = NSMenu()
        menu.addItem(withTitle: L.t("Réglages…", "Settings…"), action: #selector(openSettings), keyEquivalent: ",")
        menu.addItem(withTitle: L.t("Ouvrir le lien copié…", "Open copied link…"), action: #selector(openClipboard), keyEquivalent: "")
        menu.addItem(.separator())
        menu.addItem(withTitle: L.t("Quitter Browser Choice", "Quit Browser Choice"), action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        menu.items.forEach { if $0.action != #selector(NSApplication.terminate(_:)) { $0.target = self } }
        statusItem.menu = menu

        // Opened by hand (Finder, Spotlight) and not by a link: show the settings.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in
            guard let self, !self.gotLink else { return }
            self.openSettings()
        }
    }

    private var gotLink = false

    func application(_ application: NSApplication, open urls: [URL]) {
        gotLink = true
        for url in urls { handle(url) }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        openSettings(); return false
    }

    private func handle(_ url: URL) {
        let store = Store.shared
        store.refresh()
        let forceAsk = NSEvent.modifierFlags.contains(.option)
        if !forceAsk {
            if let r = store.rule(for: url), let c = store.choice(for: r.target) { Opener.open(url, with: c); return }
            if let d = store.config.defaultTarget, let c = store.choice(for: d) { Opener.open(url, with: c); return }
        }
        let choices = store.visibleChoices
        guard !choices.isEmpty else { NSWorkspace.shared.open(url); return }
        if !pickers.isEmpty { queue.append(url); return }   // one picker at a time
        let p = PickerController()
        pickers.append(p)
        p.show(url: url, choices: choices) { [weak self, weak p] in
            guard let self else { return }
            self.pickers.removeAll { $0 === p }
            if !self.queue.isEmpty { self.handle(self.queue.removeFirst()) }
        }
    }

    @objc func openClipboard() {
        guard let s = NSPasteboard.general.string(forType: .string)?.trimmingCharacters(in: .whitespacesAndNewlines),
              let url = URL(string: s), url.scheme?.hasPrefix("http") == true else { NSSound.beep(); return }
        let p = PickerController()
        pickers.append(p)
        p.show(url: url, choices: Store.shared.visibleChoices) { [weak self, weak p] in
            self?.pickers.removeAll { $0 === p }
        }
    }

    @objc func openSettings() {
        if settingsWindow == nil { settingsWindow = SettingsWindow.make() }
        NSApp.activate(ignoringOtherApps: true)
        settingsWindow?.makeKeyAndOrderFront(nil)
    }

    static func isDefaultBrowser() -> Bool {
        guard let u = NSWorkspace.shared.urlForApplication(toOpen: URL(string: "https://example.com")!) else { return false }
        return Bundle(url: u)?.bundleIdentifier == Bundle.main.bundleIdentifier
    }

    static func makeDefault(_ done: @escaping () -> Void) {
        let me = Bundle.main.bundleURL
        // macOS asks the user to confirm each change.
        NSWorkspace.shared.setDefaultApplication(at: me, toOpenURLsWithScheme: "http") { _ in
            NSWorkspace.shared.setDefaultApplication(at: me, toOpenURLsWithScheme: "https") { _ in
                DispatchQueue.main.async { done() }
            }
        }
    }
}

// Self-test: `open -a "Browser Choice" --args --snapshot <folder>` draws the windows into PNG files.
func snapshot(_ view: some View, size: NSSize, to url: URL) {
    let w = NSWindow(contentRect: NSRect(origin: .zero, size: size), styleMask: [.borderless], backing: .buffered, defer: false)
    let host = NSHostingView(rootView: view)
    host.frame = NSRect(origin: .zero, size: size)
    w.contentView = host
    host.layoutSubtreeIfNeeded()
    RunLoop.main.run(until: Date().addingTimeInterval(0.5))
    guard let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) else { return }
    host.cacheDisplay(in: host.bounds, to: rep)
    try? rep.representation(using: .png, properties: [:])?.write(to: url)
}

if let i = CommandLine.arguments.firstIndex(of: "--snapshot"), i + 1 < CommandLine.arguments.count {
    let dir = URL(fileURLWithPath: CommandLine.arguments[i + 1])
    _ = NSApplication.shared
    let store = Store.shared
    let lines = store.choices.map { "\($0.id)\t\($0.title)\t\($0.detail ?? "")\t\($0.kind.rawValue)" }
    var diag = lines
    for d in ["Google/Chrome/Local State", "BraveSoftware/Brave-Browser/Local State", "Microsoft Edge/Local State", "Firefox/profiles.ini", "Comet/Local State"] {
        let u = Discovery.support.appendingPathComponent(d)
        do { _ = try Data(contentsOf: u); diag.append("READ OK \(d)") } catch { diag.append("READ FAIL \(d): \(error.localizedDescription)") }
    }
    try? diag.joined(separator: "\n").write(to: dir.appendingPathComponent("choices.txt"), atomically: true, encoding: .utf8)
    let pm = PickerModel(url: URL(string: "https://mail.google.com/mail/u/0/#inbox")!, choices: store.visibleChoices)
    let pv = NSHostingView(rootView: PickerView(model: pm)).fittingSize
    snapshot(PickerView(model: pm).background(Color(nsColor: .windowBackgroundColor)), size: pv, to: dir.appendingPathComponent("picker.png"))
    snapshot(GeneralSettings().background(Color(nsColor: .windowBackgroundColor)), size: NSSize(width: 620, height: 600), to: dir.appendingPathComponent("general.png"))
    snapshot(ProfilesSettings().frame(height: 1300).background(Color(nsColor: .windowBackgroundColor)), size: NSSize(width: 620, height: 1300), to: dir.appendingPathComponent("profiles.png"))
    snapshot(RulesSettings().background(Color(nsColor: .windowBackgroundColor)), size: NSSize(width: 620, height: 520), to: dir.appendingPathComponent("rules.png"))
    exit(0)
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
