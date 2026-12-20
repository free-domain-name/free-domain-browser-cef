// SPDX-License-Identifier: GPL-3.0-only
// Copyright (C) 2026 Free Domain Name contributors

import SwiftUI
import WebKit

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

                StatusBar(tab: tab)
            } else {
                Spacer()
            }
        }
        .background(Color(.systemBackground))
        .sheet(item: $model.conflict) { conflict in
            ConflictSheet(conflict: conflict) { registry in
                model.choose(conflict, registry: registry)
            }
            .presentationDetents([.height(320)])
        }
        .task { model.start() }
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

    var body: some View {
        HStack(spacing: 7) {
            Circle()
                .fill(tab.source.tint)
                .frame(width: 6, height: 6)
            Text(tab.source.label)
                .font(.caption2.weight(.semibold))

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
