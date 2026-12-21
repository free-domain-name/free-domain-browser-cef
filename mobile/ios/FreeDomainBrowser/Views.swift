// SPDX-License-Identifier: GPL-3.0-only
// Copyright (C) 2026 Free Domain Name contributors

import OSLog
import SwiftUI
import WebKit

private let surfaceLog = Logger(subsystem: "org.free-domain.browser.ios", category: "library")

/// What a screen is showing, said out loud, so a headless run can check the
/// list it drew without reading a screenshot. Debug only: it names pages.
private func logSurface(_ name: String, rows: [String]) {
    #if DEBUG
    surfaceLog.info("[ui] \(name, privacy: .public) \(rows.count) rows: \(rows.joined(separator: " | "), privacy: .public)")
    #endif
}

struct BrowserScreen: View {
    @ObservedObject var model: BrowserModel
    @FocusState private var addressFocused: Bool

    var body: some View {
        VStack(spacing: 0) {
            TabStrip(model: model)

            if let tab = model.activeTab {
                BrowserToolbar(model: model, tab: tab, addressFocused: $addressFocused)

                if model.isResolving || tab.isLoading {
                    ProgressView(value: max(0.05, min(tab.progress, 1)))
                        .progressViewStyle(.linear)
                        .tint(.teal)
                }

                WebViewContainer(webView: tab.webView)
                    .background(Color(.systemBackground))

                StatusBar(tab: tab, engine: model.engineBar)
                LibraryBar(model: model, tab: tab)
            } else {
                Spacer()
            }
        }
        .background(Color(.systemBackground))
        // The settings screen's theme, applied to the shell's own chrome. The
        // app observes the model, so choosing a theme repaints without a relaunch.
        .preferredColorScheme(BrowserScreen.scheme(for: model.settings.settings.theme))
        .sheet(item: $model.conflict) { conflict in
            ConflictSheet(conflict: conflict) { registry in
                model.choose(conflict, registry: registry)
            }
            .presentationDetents([.height(320)])
        }
        .sheet(item: $model.sheet) { surface in
            switch surface {
            case .bookmarks:
                BookmarksSheet(model: model)
            case .history:
                HistorySheet(model: model)
            case .settings:
                SettingsSheet(model: model)
            }
        }
        .task { model.start() }
    }

    static func scheme(for theme: String) -> ColorScheme? {
        switch theme {
        case "light": return .light
        case "dark": return .dark
        default: return nil
        }
    }
}

struct TabStrip: View {
    @ObservedObject var model: BrowserModel

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach(model.tabs) { tab in
                    HStack(spacing: 6) {
                        Text(tab.title.isEmpty ? "New tab" : tab.title)
                            .lineLimit(1)
                            .font(.caption.weight(.medium))
                        if model.tabs.count > 1 {
                            Button {
                                model.close(tab)
                            } label: {
                                Image(systemName: "xmark")
                                    .font(.system(size: 8, weight: .bold))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(tab.id == model.activeID
                                ? Color.teal.opacity(0.18)
                                : Color(.secondarySystemBackground))
                    .clipShape(Capsule())
                    .contentShape(Capsule())
                    .onTapGesture { model.select(tab) }
                }

                Button {
                    _ = model.newTab(startPage: true)
                } label: {
                    Image(systemName: "plus").font(.caption.weight(.bold))
                }
                .buttonStyle(.plain)
                .padding(.horizontal, 8)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
        }
    }
}

struct BrowserToolbar: View {
    @ObservedObject var model: BrowserModel
    @ObservedObject var tab: Tab
    var addressFocused: FocusState<Bool>.Binding

    var body: some View {
        HStack(spacing: 10) {
            Button {
                tab.webView.goBack()
                tab.refreshFlags()
            } label: {
                Image(systemName: "chevron.backward")
            }
            .disabled(!tab.canGoBack)

            Button {
                tab.webView.goForward()
                tab.refreshFlags()
            } label: {
                Image(systemName: "chevron.forward")
            }
            .disabled(!tab.canGoForward)

            Button {
                if tab.isLoading { tab.webView.stopLoading() } else { tab.webView.reload() }
            } label: {
                Image(systemName: tab.isLoading ? "xmark" : "arrow.clockwise")
            }

            TextField("Name or address", text: $model.address)
                .focused(addressFocused)
                // A UI test reads the address back after a deep link, which is
                // the only part of the delivery it can see from outside.
                .accessibilityIdentifier("address")
                .keyboardType(.URL)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .textFieldStyle(.roundedBorder)
                .submitLabel(.go)
                .onSubmit { model.submit() }
                .onChange(of: tab.address) { _, newValue in
                    if !addressFocused.wrappedValue { model.address = newValue }
                }

            Button {
                model.submit()
            } label: {
                Image(systemName: "arrow.right.circle.fill")
            }
        }
        .font(.system(size: 15, weight: .medium))
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
    }
}

struct StatusBar: View {
    @ObservedObject var tab: Tab
    /// The WebKit build the page named, or empty until one has answered.
    let engine: String

    var body: some View {
        HStack(spacing: 7) {
            Circle()
                .fill(tab.source.tint)
                .frame(width: 6, height: 6)
            Text(tab.source.label)
                .font(.caption2.weight(.semibold))

            if !engine.isEmpty {
                Text(engine)
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
                    .lineLimit(1)
            }

            if let error = tab.lastError, !error.isEmpty {
                Text(error)
                    .font(.caption2)
                    .foregroundStyle(.orange)
                    .lineLimit(1)
            }

            Spacer()

            if let host = URL(string: tab.address)?.host, tab.source != .start, tab.source != .claim {
                Text(host)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 5)
        .background(Color(.secondarySystemBackground).opacity(0.55))
    }
}

struct WebViewContainer: UIViewRepresentable {
    let webView: WKWebView

    func makeUIView(context: Context) -> UIView {
        let container = UIView()
        container.backgroundColor = .systemBackground
        return container
    }

    func updateUIView(_ container: UIView, context: Context) {
        guard webView.superview !== container else { return }
        container.subviews.forEach { $0.removeFromSuperview() }
        webView.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(webView)
        NSLayoutConstraint.activate([
            webView.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            webView.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            webView.topAnchor.constraint(equalTo: container.topAnchor),
            webView.bottomAnchor.constraint(equalTo: container.bottomAnchor),
        ])
    }
}

struct ConflictSheet: View {
    let conflict: NameConflict
    let choose: (Bool) -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(conflict.name)
                .font(.title3.weight(.semibold))
            Text("This name exists in the registry and in public DNS. Where should it go?")
                .font(.subheadline)
                .foregroundStyle(.secondary)

            Button {
                choose(true)
                dismiss()
            } label: {
                Label("Open the registry record", systemImage: "shippingbox")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)

            Button {
                choose(false)
                dismiss()
            } label: {
                Label("Open the public website", systemImage: "globe")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered)

            Spacer(minLength: 0)
        }
        .padding(20)
    }
}

/// The three things the phone can do that a page cannot: keep a page, show the
/// pages already seen, and change the browser's own settings.
struct LibraryBar: View {
    @ObservedObject var model: BrowserModel
    @ObservedObject var tab: Tab

    var body: some View {
        HStack(spacing: 26) {
            Button {
                model.toggleBookmark()
            } label: {
                Label(
                    model.isBookmarked(tab.address) ? "Bookmarked" : "Bookmark",
                    systemImage: model.isBookmarked(tab.address) ? "star.fill" : "star"
                )
                .labelStyle(.iconOnly)
                .foregroundStyle(model.isBookmarked(tab.address) ? Color.teal : Color.primary)
            }
            .disabled(tab.address.isEmpty)
            .accessibilityIdentifier("bookmark")

            Button {
                model.sheet = .history
            } label: {
                Label("History", systemImage: "clock.arrow.circlepath").labelStyle(.iconOnly)
            }
            .accessibilityIdentifier("history")

            Button {
                model.sheet = .settings
            } label: {
                Label("Settings", systemImage: "gearshape").labelStyle(.iconOnly)
            }
            .accessibilityIdentifier("settings")

            Spacer()
        }
        .font(.system(size: 17, weight: .medium))
        .padding(.horizontal, 20)
        .padding(.vertical, 8)
        .background(Color(.secondarySystemBackground))
    }
}

struct BookmarksSheet: View {
    @ObservedObject var model: BrowserModel
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Group {
                if model.library.bookmarks.isEmpty {
                    ContentUnavailableView(
                        "No bookmarks",
                        systemImage: "star",
                        description: Text("Tap the star under a page to keep it here.")
                    )
                } else {
                    List {
                        ForEach(model.library.bookmarks) { bookmark in
                            Button {
                                model.open(bookmark.address)
                            } label: {
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(bookmark.name).lineLimit(1)
                                    Text(bookmark.address)
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1)
                                }
                            }
                            .tint(.primary)
                            .swipeActions {
                                Button(role: .destructive) {
                                    model.library.removeBookmark(address: bookmark.address)
                                } label: {
                                    Label("Remove", systemImage: "trash")
                                }
                            }
                        }
                    }
                }
            }
            .navigationTitle("Bookmarks")
            .navigationBarTitleDisplayMode(.inline)
            .onAppear { logSurface("bookmarks", rows: model.library.bookmarks.map(\.address)) }
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }
}

struct HistorySheet: View {
    @ObservedObject var model: BrowserModel
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Group {
                if model.library.history.isEmpty {
                    ContentUnavailableView(
                        "Nothing yet",
                        systemImage: "clock",
                        description: Text("Every registry name and website this phone opens lands here.")
                    )
                } else {
                    List {
                        ForEach(model.library.history) { entry in
                            Button {
                                model.open(entry.address)
                            } label: {
                                HStack {
                                    VStack(alignment: .leading, spacing: 3) {
                                        Text(entry.name).lineLimit(1)
                                        Text(entry.address)
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                            .lineLimit(1)
                                    }
                                    Spacer()
                                    Text(entry.visitedAt, format: .relative(presentation: .named))
                                        .font(.caption2)
                                        .foregroundStyle(.tertiary)
                                }
                            }
                            .tint(.primary)
                            .swipeActions {
                                Button(role: .destructive) {
                                    model.library.removeHistory(entry)
                                } label: {
                                    Label("Remove", systemImage: "trash")
                                }
                            }
                        }
                    }
                }
            }
            .navigationTitle("History")
            .navigationBarTitleDisplayMode(.inline)
            .onAppear { logSurface("history", rows: model.library.history.map(\.address)) }
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Clear", role: .destructive) {
                        model.library.clearHistory()
                    }
                    .disabled(model.library.history.isEmpty)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }
}

/// What the settings screen is editing until Save is pressed. A plain object
/// rather than `@State`: this toolchain's macro plugin does not run in the
/// sandbox the app is built in, and property wrappers work without it.
final class SettingsDraft: ObservableObject {
    @Published var home = ""
    @Published var cookies = true
    @Published var theme = "system"

    func fill(from settings: ShellSettings) {
        home = settings.home
        cookies = settings.cookies
        theme = settings.theme
    }

    var shellSettings: ShellSettings {
        ShellSettings(home: home, cookies: cookies, theme: theme)
    }
}

struct SettingsSheet: View {
    @ObservedObject var model: BrowserModel
    @Environment(\.dismiss) private var dismiss

    @StateObject private var draft = SettingsDraft()

    private func logSettings() {
        #if DEBUG
        logSurface(
            "settings",
            rows: [
                "engine \(model.engineBar.isEmpty ? "unknown" : model.engineBar)",
                "system \(Engine.deviceLine())",
                "theme \(draft.theme)",
                "cookies \(draft.cookies)",
                "home \(draft.home.isEmpty ? "start page" : draft.home)",
            ]
        )
        #endif
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("Theme", selection: $draft.theme) {
                        Text("System").tag("system")
                        Text("Light").tag("light")
                        Text("Dark").tag("dark")
                    }
                    Toggle("Keep cookies", isOn: $draft.cookies)
                } header: {
                    Text("Appearance")
                } footer: {
                    Text("Cookies apply to the next tab you open; a page that is already loaded keeps the store it started with.")
                }

                Section {
                    TextField("Start page (empty for the start page)", text: $draft.home)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .keyboardType(.URL)
                } header: {
                    Text("Home")
                } footer: {
                    Text("Where an empty address bar goes. A registry name is enough: fdn://name.")
                }

                Section("Data") {
                    Button("Clear history (\(model.library.history.count))", role: .destructive) {
                        model.library.clearHistory()
                    }
                    .disabled(model.library.history.isEmpty)
                    Button("Clear bookmarks (\(model.library.bookmarks.count))", role: .destructive) {
                        for bookmark in model.library.bookmarks {
                            model.library.removeBookmark(address: bookmark.address)
                        }
                    }
                    .disabled(model.library.bookmarks.isEmpty)
                }

                Section {
                    LabeledContent("Engine", value: model.engineBar.isEmpty ? "unknown until a page has loaded" : model.engineBar)
                    LabeledContent("System", value: Engine.deviceLine())
                } header: {
                    Text("Engine")
                } footer: {
                    Text("WKWebView has no public API for the version of WebKit it runs, so the engine line is the WebKit build the page's user agent names, not a Safari number. The system line comes from the device, because Apple freezes the OS version in that user agent: on an iOS 26.1 simulator it still says iOS 18.7. Android names the WebView package instead, which is why that shell shows a version there.")
                        .font(.footnote)
                }

                Section {
                    Text("This shell has no density, custom CSS or Do Not Track switch: the desktop build has all three, and none of them has an honest equivalent on WKWebView.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            // What the sheet says it runs on, for a headless run that cannot
            // read the screen: the rows it draws, said out loud.
            .onAppear { logSettings() }
            .onChange(of: model.engineBar) { _ in logSettings() }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        model.applySettings(draft.shellSettings)
                        dismiss()
                    }
                }
            }
            .onAppear {
                draft.fill(from: model.settings.settings)
                logSurface("settings", rows: [
                    "theme=\(draft.theme)",
                    "cookies=\(draft.cookies)",
                    "home=\(draft.home)",
                ])
            }
        }
    }
}
