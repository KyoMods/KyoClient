// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 KyoMods

import KyoShared
import SwiftUI
import UIKit

struct ServersView: View {
    @Environment(VPNStore.self) private var store
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AppStorage(Appearance.tintKey) private var tintHex = Appearance.defaultTintHex
    let iconManager: AppIconManager
    @State private var importing = false
    @State private var search = ""
    @State private var addSheetMode: AddServerSheet.Mode?
    @State private var collapsedSections: Set<String> = []

    private var accent: Color {
        Appearance.color(hex: tintHex)
    }

    private var filteredNodes: [ServerNode] {
        let query = search.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return store.nodes }
        return store.nodes.filter {
            $0.name.localizedCaseInsensitiveContains(query)
                || $0.server.localizedCaseInsensitiveContains(query)
        }
    }

    private var manualNodes: [ServerNode] {
        let subIDs = Set(store.subscriptions.map(\.id))
        return filteredNodes.filter { node in
            guard let sid = node.subscriptionID else { return true }
            return !subIDs.contains(sid)
        }
    }

    private var isEmpty: Bool {
        store.nodes.isEmpty && store.subscriptions.isEmpty
    }

    var body: some View {
        @Bindable var model = store
        NavigationStack {
            Group {
                if isEmpty {
                    emptyState
                } else {
                    serversList
                        .searchable(
                            text: $search,
                            placement: .navigationBarDrawer(displayMode: .automatic),
                            prompt: "Поиск"
                        )
                        .refreshable {
                            if !store.subscriptions.isEmpty {
                                await store.refreshAllSubscriptions()
                            } else {
                                await store.testAllLatencies()
                            }
                        }
                }
            }
            .safeAreaInset(edge: .bottom) {
                if !store.nodes.isEmpty || store.connectionState.isActive || store.connectionState.isBusy || store.isPreparingTunnel {
                    TunnelDockBar()
                        .frame(maxWidth: 560)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 8)
                }
            }
            .navigationTitle(isEmpty ? "" : "Серверы")
            .navigationBarTitleDisplayMode(isEmpty ? .inline : .large)
            .navigationDestination(isPresented: $model.showsSettings) {
                SettingsView(iconManager: iconManager)
            }
            .onChange(of: isEmpty) { if isEmpty { search = "" } }
            .toolbar { toolbarContent }
            .sheet(item: $addSheetMode) { mode in
                AddServerSheet(initialMode: mode)
            }
        }
    }

    @ToolbarContentBuilder
    private var toolbarContent: some ToolbarContent {
        ToolbarItem(placement: .topBarLeading) {
            Button("Настройки", systemImage: "gearshape") {
                store.showsSettings = true
            }
        }
        if !isEmpty {
            ToolbarItem(placement: .topBarTrailing) {
                Menu { addMenuItems } label: {
                    if importing { ProgressView() } else { Image(systemName: "plus") }
                }
                .disabled(importing)
                .accessibilityLabel("Добавить сервер")
            }
        }
    }

    @ViewBuilder
    private var addMenuItems: some View {
        Button("Из буфера обмена", systemImage: "doc.on.clipboard") {
            pasteFromClipboard()
        }
        Button("Ввести вручную", systemImage: "square.and.pencil") {
            addSheetMode = .link
        }
        Button("Подписка по ссылке", systemImage: "link") {
            addSheetMode = .subscription
        }
    }

    private var emptyState: some View {
        ScrollView {
            VStack(spacing: 0) {
                Image("KyoMark")
                    .resizable()
                    .scaledToFit()
                    .frame(width: 120, height: 120)
                    .accessibilityHidden(true)
                Text("KyoClient")
                    .font(.largeTitle.weight(.semibold))
                    .accessibilityAddTraits(.isHeader)
                Text("Для подключения понадобится ссылка на сервер или подписку")
                    .font(.body)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 300)
                    .padding(.top, 8)
                Menu {
                    addMenuItems
                } label: {
                    if importing {
                        ProgressView().frame(minWidth: 180, minHeight: 28)
                    } else {
                        Label("Добавить сервер", systemImage: "plus")
                            .font(.headline)
                            .padding(.horizontal, 12)
                    }
                }
                .buttonStyle(.glassProminent)
                .controlSize(.large)
                .disabled(importing)
                .padding(.top, 28)
            }
            .padding(24)
            .frame(maxWidth: .infinity)
        }
        .defaultScrollAnchor(.center, for: .alignment)
        .scrollBounceBehavior(.basedOnSize)
    }

    private var serversList: some View {
        List {
            if filteredNodes.isEmpty && !search.isEmpty {
                ContentUnavailableView.search(text: search)
                    .listRowSeparator(.hidden)
                    .listRowBackground(Color.clear)
            }

            if !store.subscriptions.isEmpty {
                ForEach(store.subscriptions) { sub in
                    let subNodes = filteredNodes.filter { $0.subscriptionID == sub.id }
                    let key = "sub-\(sub.id.uuidString)"
                    let isExpanded = !search.isEmpty || !collapsedSections.contains(key)

                    if !subNodes.isEmpty || search.isEmpty {
                        ServerSectionHeader(
                            title: sub.name,
                            count: subNodes.count,
                            expanded: isExpanded,
                            onRefresh: { Task { await store.refreshSubscription(sub) } },
                            onToggle: { toggleSection(key) }
                        )
                        .listRowInsets(EdgeInsets())
                        .listRowSeparator(.hidden)
                        .listRowBackground(Color.clear)

                        if isExpanded {
                            nodeRows(subNodes)
                        }
                    }
                }
            }

            if store.subscriptions.isEmpty {
                nodeRows(manualNodes)
            } else if !manualNodes.isEmpty {
                let key = "manual"
                let isExpanded = !search.isEmpty || !collapsedSections.contains(key)

                ServerSectionHeader(
                    title: "Добавленные",
                    count: manualNodes.count,
                    expanded: isExpanded,
                    onRefresh: nil,
                    onToggle: { toggleSection(key) }
                )
                .padding(.top, 8)
                .listRowInsets(EdgeInsets())
                .listRowSeparator(.hidden)
                .listRowBackground(Color.clear)

                if isExpanded {
                    nodeRows(manualNodes)
                }
            }
        }
        .listStyle(.plain)
        .scrollDismissesKeyboard(.immediately)
    }

    @ViewBuilder
    private func nodeRows(_ items: [ServerNode]) -> some View {
        ForEach(Array(items.enumerated()), id: \.element.id) { index, node in
            VStack(spacing: 0) {
                ServerRow(
                    node: node,
                    accent: accent,
                    isSelected: store.selectedNode?.id == node.id,
                    isConnectedHere: store.selectedNode?.id == node.id && store.connectionState == .connected,
                    isPinging: store.pingingNodeIDs.contains(node.id),
                    onSelect: { Task { await store.selectNode(node) } },
                    onPing: { Task { await store.testLatency(for: node) } },
                    onToggleConnect: {
                        Task {
                            if store.selectedNode?.id != node.id {
                                await store.selectNode(node)
                                if store.connectionState.isActive { return }
                            }
                            await store.toggleConnection()
                        }
                    },
                    onCopyURI: {
                        if let uri = node.originalURI {
                            UIPasteboard.general.string = uri
                            store.showToast("Ссылка скопирована")
                        }
                    },
                    onDelete: { store.deleteNode(node) }
                )
                if index < items.count - 1 {
                    Divider()
                        .padding(.leading, 52)
                        .padding(.trailing, 16)
                        .opacity(0.32)
                }
            }
            .listRowInsets(EdgeInsets())
            .listRowSeparator(.hidden)
            .listRowBackground(Color.clear)
            .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                Button("Удалить", systemImage: "trash", role: .destructive) {
                    store.deleteNode(node)
                }
            }
            .swipeActions(edge: .leading, allowsFullSwipe: true) {
                Button("Пинг", systemImage: "bolt") {
                    Task { await store.testLatency(for: node) }
                }
                .tint(Appearance.semanticGreen)
            }
        }
    }

    private func toggleSection(_ key: String) {
        withAnimation(reduceMotion ? nil : Appearance.stateChange) {
            if collapsedSections.contains(key) {
                collapsedSections.remove(key)
            } else {
                collapsedSections.insert(key)
            }
        }
    }

    private func pasteFromClipboard() {
        guard let text = UIPasteboard.general.string?.trimmingCharacters(in: .whitespacesAndNewlines),
              !text.isEmpty else {
            store.showToast("Буфер обмена пуст")
            return
        }
        if text.hasPrefix("https://") || text.hasPrefix("http://") {
            importing = true
            Task {
                defer { importing = false }
                do {
                    _ = try await store.addSubscription(name: "", urlString: text)
                } catch {
                    store.activeError = error.localizedDescription
                }
            }
        } else {
            do {
                _ = try store.importNodes(from: text)
            } catch {
                store.activeError = error.localizedDescription
            }
        }
    }
}

private struct ServerSectionHeader: View {
    let title: String
    let count: Int
    let expanded: Bool
    let onRefresh: (() -> Void)?
    let onToggle: () -> Void

    var body: some View {
        HStack(spacing: 8) {
            Button(action: onToggle) {
                HStack(spacing: 8) {
                    Text(title)
                        .font(.headline)
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                    Text(count, format: .number).monospacedDigit()
                    Image(systemName: expanded ? "chevron.down" : "chevron.right")
                        .font(.caption.weight(.semibold))
                    Spacer()
                }
                .foregroundStyle(.secondary)
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if let onRefresh {
                Button(action: onRefresh) {
                    Image(systemName: "arrow.clockwise")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(PressScaleButtonStyle())
                .accessibilityLabel("Обновить \(title)")
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 12)
        .padding(.bottom, 4)
    }
}

private struct ServerRow: View {
    let node: ServerNode
    let accent: Color
    let isSelected: Bool
    let isConnectedHere: Bool
    let isPinging: Bool
    let onSelect: () -> Void
    let onPing: () -> Void
    let onToggleConnect: () -> Void
    let onCopyURI: () -> Void
    let onDelete: () -> Void

    private var subtitle: String {
        if node.proto == .customJSON { return "Своя конфигурация" }
        let transport: String
        switch node.proto {
        case .hysteria2, .tuic: transport = "QUIC"
        case .shadowsocks: return node.proto.displayName
        default: transport = (node.network ?? "tcp").uppercased()
        }
        return "\(node.proto.displayName) · \(transport)"
    }

    private func flag(_ code: String?) -> some View {
        Group {
            if let code, let image = UIImage(named: "Flags/\(code).png") {
                Image(uiImage: image).resizable().scaledToFill()
            } else {
                Image(systemName: "globe")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
        }
        .frame(width: 26, height: 26)
        .clipShape(.rect(cornerRadius: 7))
        .overlay {
            RoundedRectangle(cornerRadius: 7)
                .strokeBorder(.primary.opacity(0.12), lineWidth: 0.5)
        }
        .accessibilityHidden(true)
    }

    var body: some View {
        let location = ServerLocation(name: node.name, hint: node.regionHint)
        HStack(spacing: 10) {
            Button(action: onSelect) {
                HStack(spacing: 10) {
                    flag(location.code)
                    VStack(alignment: .leading, spacing: 1) {
                        HStack(spacing: 5) {
                            Text(location.title)
                                .font(.subheadline.weight(isSelected ? .semibold : .medium))
                                .foregroundStyle(.primary)
                                .lineLimit(1)
                            if isSelected {
                                Image(systemName: "checkmark")
                                    .font(.caption.weight(.bold))
                                    .foregroundStyle(accent)
                                    .accessibilityHidden(true)
                            }
                        }
                        HStack(spacing: 4) {
                            if isConnectedHere {
                                Image(systemName: "lock.fill")
                                    .foregroundStyle(accent)
                                    .accessibilityHidden(true)
                            }
                            Text(isConnectedHere ? "VPN подключён" : subtitle)
                        }
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                    }
                    Spacer(minLength: 0)
                }
                .frame(minHeight: 44)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityAddTraits(isSelected ? .isSelected : [])

            if node.proto != .customJSON && node.port > 0 {
                Button(action: onPing) {
                    Group {
                        if isPinging {
                            ProgressView().controlSize(.small)
                        } else if let ms = node.latencyMs {
                            Text("\(ms) мс").monospacedDigit()
                        } else if node.lastTestedAt != nil {
                            Text("Нет ответа")
                        } else {
                            Image(systemName: "waveform.path.ecg")
                        }
                    }
                    .font(.caption.weight(.medium))
                    .foregroundStyle(node.latencyMs != nil ? Appearance.latencyColor(node.latencyMs) : .secondary)
                    .frame(minWidth: 44, minHeight: 44, alignment: .trailing)
                    .contentShape(.rect)
                }
                .buttonStyle(PressScaleButtonStyle())
                .disabled(isPinging)
                .accessibilityLabel("Пинг, \(node.name)")
                .accessibilityValue(isPinging ? "Проверка" : node.latencyMs.map { "\($0) мс" } ?? (node.lastTestedAt == nil ? "Не проверен" : "Нет ответа"))
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 3)
        .background {
            if isSelected {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(accent.opacity(0.11))
            }
        }
        .padding(.horizontal, 8)
        .contextMenu {
            Button(isConnectedHere ? "Отключить" : "Подключиться", systemImage: isConnectedHere ? "stop.circle" : "power", action: onToggleConnect)
            if node.proto != .customJSON && node.port > 0 {
                Button("Проверить пинг", systemImage: "bolt", action: onPing)
            }
            if node.originalURI != nil {
                Button("Скопировать", systemImage: "doc.on.doc", action: onCopyURI)
            }
            Divider()
            Button("Удалить", systemImage: "trash", role: .destructive, action: onDelete)
        }
    }
}
