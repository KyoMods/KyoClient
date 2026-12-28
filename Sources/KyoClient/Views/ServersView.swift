import KyoShared
import SwiftUI
import UIKit

/// Main KyoSign-style Library screen dedicated to servers (occupying the majority of the viewport).
struct ServersView: View {
    @Environment(VPNStore.self) private var store
    @State private var search = ""
    @State private var addSheetMode: AddServerSheet.Mode?
    @State private var collapsedSections: Set<String> = []
    @State private var configPreviewNode: ServerNode?

    private var filteredNodes: [ServerNode] {
        let query = search.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return store.nodes }
        return store.nodes.filter {
            $0.name.localizedCaseInsensitiveContains(query)
                || $0.server.localizedCaseInsensitiveContains(query)
                || $0.proto.displayName.localizedCaseInsensitiveContains(query)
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
        NavigationStack {
            serversList
                .scrollDisabled(isEmpty)
                .scrollDismissesKeyboard(.immediately)
                .overlay {
                    if isEmpty {
                        emptyState
                    }
                }
                .navigationTitle("Серверы")
                .searchable(
                    text: $search,
                    placement: .navigationBarDrawer(displayMode: .automatic),
                    prompt: "Поиск"
                )
                .toolbar { toolbarContent }
                .refreshable {
                    if !store.subscriptions.isEmpty {
                        await store.refreshAllSubscriptions()
                    } else if !store.nodes.isEmpty {
                        await store.testAllLatencies()
                    }
                }
                .sheet(item: $addSheetMode) { mode in
                    AddServerSheet(initialMode: mode)
                }
                .sheet(item: $configPreviewNode) { node in
                    ConfigPreviewSheet(node: node, configJSON: store.generatedConfigPreview(for: node))
                }
        }
    }

    @ToolbarContentBuilder
    private var toolbarContent: some ToolbarContent {
        if !store.nodes.isEmpty {
            ToolbarItem(placement: .topBarLeading) {
                Button {
                    Task { await store.testAllLatencies() }
                } label: {
                    if store.isTestingLatency {
                        ProgressView()
                    } else {
                        Image(systemName: "bolt.horizontal")
                    }
                }
                .accessibilityLabel("Проверить пинг всех серверов")
            }
        }

        ToolbarItem(placement: .topBarTrailing) {
            Menu {
                Button("Из буфера обмена", systemImage: "doc.on.clipboard") {
                    pasteFromClipboard()
                }
                Button("Ссылка или JSON", systemImage: "plus.square") {
                    addSheetMode = .linkOrJSON
                }
                Button("Добавить подписку", systemImage: "link") {
                    addSheetMode = .subscription
                }
            } label: {
                Image(systemName: "plus")
            }
            .accessibilityLabel("Добавить сервер или подписку")
        }
    }

    private var emptyState: some View {
        ContentUnavailableView {
            Label("Нет серверов", systemImage: "server.rack")
        } description: {
            Text("Вставьте ссылку VLESS, Hysteria2, Trojan, Shadowsocks, TUIC или URL подписки.")
        } actions: {
            Button("Из буфера") { pasteFromClipboard() }
                .buttonStyle(.glass)
            Button("Добавить") { addSheetMode = .linkOrJSON }
                .buttonStyle(.glassProminent)
        }
    }

    private var serversList: some View {
        List {
            if !isEmpty && filteredNodes.isEmpty && !search.isEmpty {
                ContentUnavailableView.search(text: search)
                    .listRowSeparator(.hidden)
                    .listRowBackground(Color.clear)
            }

            if !store.subscriptions.isEmpty {
                ForEach(store.subscriptions) { sub in
                    let subNodes = filteredNodes.filter { $0.subscriptionID == sub.id }
                    let key = "sub-\(sub.id.uuidString)"
                    let isExpanded = !collapsedSections.contains(key)

                    if !subNodes.isEmpty || search.isEmpty {
                        ServerSectionHeader(
                            title: sub.name,
                            count: subNodes.count,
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

            if !manualNodes.isEmpty {
                let key = "manual"
                let isExpanded = !collapsedSections.contains(key)
                let title = store.subscriptions.isEmpty ? "Доступные" : "Вручную"

                ServerSectionHeader(
                    title: title,
                    count: manualNodes.count,
                    onRefresh: nil,
                    onToggle: { toggleSection(key) }
                )
                .padding(.top, store.subscriptions.isEmpty ? 0 : 10)
                .listRowInsets(EdgeInsets())
                .listRowSeparator(.hidden)
                .listRowBackground(Color.clear)

                if isExpanded {
                    nodeRows(manualNodes)
                }
            }
        }
        .listStyle(.plain)
    }

    @ViewBuilder
    private func nodeRows(_ items: [ServerNode]) -> some View {
        ForEach(Array(items.enumerated()), id: \.element.id) { index, node in
            VStack(spacing: 0) {
                ServerRow(
                    node: node,
                    isSelected: store.selectedNode?.id == node.id,
                    isConnectedHere: store.selectedNode?.id == node.id && store.connectionState == .connected,
                    isPinging: store.pingingNodeIDs.contains(node.id),
                    onSelect: { Task { await store.selectNode(node) } },
                    onPing: { Task { await store.testLatency(for: node) } },
                    onToggleConnect: {
                        Task {
                            if store.selectedNode?.id != node.id {
                                await store.selectNode(node)
                            }
                            await store.toggleConnection()
                        }
                    },
                    onShowConfig: { configPreviewNode = node },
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
                        .padding(.leading, 68)
                        .opacity(0.35)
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
        withAnimation(.easeOut(duration: 0.18)) {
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
            addSheetMode = .linkOrJSON
            return
        }
        if text.hasPrefix("https://") || text.hasPrefix("http://") {
            Task {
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

/// Collapsible section header matching KyoSign's LibrarySectionHeader rhythm.
private struct ServerSectionHeader: View {
    let title: String
    let count: Int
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
                    Spacer()
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if let onRefresh {
                Button(action: onRefresh) {
                    Image(systemName: "arrow.clockwise")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .frame(width: 26, height: 26)
                        .contentShape(Rectangle())
                }
                .buttonStyle(PressScaleButtonStyle())
                .accessibilityLabel("Обновить \(title)")
            }

            Text("\(count)")
                .font(.caption2.weight(.medium))
                .monospacedDigit()
                .foregroundStyle(.secondary)
                .frame(minWidth: 22, minHeight: 22)
                .padding(.horizontal, 5)
                .background(Color(.tertiarySystemFill), in: Capsule())
        }
        .padding(.horizontal, 16)
        .padding(.top, 12)
        .padding(.bottom, 4)
    }
}

/// Clean KyoSign-style 2-line server row: 40×40 protocol badge, title + endpoint, and compact 26pt latency pill.
private struct ServerRow: View {
    let node: ServerNode
    let isSelected: Bool
    let isConnectedHere: Bool
    let isPinging: Bool
    let onSelect: () -> Void
    let onPing: () -> Void
    let onToggleConnect: () -> Void
    let onShowConfig: () -> Void
    let onCopyURI: () -> Void
    let onDelete: () -> Void

    private var shortCode: String {
        switch node.proto {
        case .vless: return "VL"
        case .vmess: return "VM"
        case .trojan: return "TR"
        case .shadowsocks: return "SS"
        case .hysteria2: return "HY2"
        case .tuic: return "TU"
        case .customJSON: return "JS"
        }
    }

    private var subtitle: String {
        var parts = [node.proto.displayName]
        if let sec = node.securityTag {
            parts.append(sec)
        }
        if node.proto != .customJSON {
            parts.append(node.endpointDescription)
        }
        return parts.joined(separator: "  ")
    }

    var body: some View {
        HStack(spacing: 12) {
            HStack(spacing: 12) {
                protocolBadge

                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text(node.name)
                            .font(.body.weight(.medium))
                            .foregroundStyle(.primary)
                            .lineLimit(1)
                        if isSelected {
                            Image(systemName: "checkmark")
                                .font(.caption.weight(.bold))
                                .foregroundStyle(isConnectedHere ? AnyShapeStyle(Appearance.semanticGreen) : AnyShapeStyle(.tint))
                        }
                    }

                    Text(subtitle)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                        .lineLimit(1)
                }

                Spacer(minLength: 4)
            }
            .contentShape(Rectangle())
            .onTapGesture(perform: onSelect)

            latencyPill
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 9)
        .background(isSelected ? Color.accentColor.opacity(0.06) : Color.clear)
        .contextMenu {
            Button(isConnectedHere ? "Отключить" : "Подключиться", systemImage: isConnectedHere ? "stop.circle" : "power", action: onToggleConnect)
            Button("Проверить пинг", systemImage: "bolt", action: onPing)
            Button("Конфиг sing-box", systemImage: "doc.text", action: onShowConfig)
            if node.originalURI != nil {
                Button("Скопировать ссылку", systemImage: "doc.on.doc", action: onCopyURI)
            }
            Divider()
            Button("Удалить", systemImage: "trash", role: .destructive, action: onDelete)
        }
    }

    private var protocolBadge: some View {
        let shape = RoundedRectangle(cornerRadius: 10, style: .continuous)
        return ZStack(alignment: .topTrailing) {
            Text(shortCode)
                .font(.caption.weight(.semibold))
                .monospaced()
                .foregroundStyle(isSelected ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary))
                .frame(width: 40, height: 40)
                .background(
                    isSelected ? AnyShapeStyle(Color.accentColor.opacity(0.14)) : AnyShapeStyle(Color(.secondarySystemFill)),
                    in: shape
                )
                .overlay {
                    shape.strokeBorder(
                        isConnectedHere ? Appearance.semanticGreen : Color(.separator).opacity(0.35),
                        lineWidth: isConnectedHere ? 1.5 : 0.5
                    )
                }

            if isConnectedHere {
                Circle()
                    .fill(Appearance.semanticGreen)
                    .frame(width: 9, height: 9)
                    .overlay {
                        Circle().strokeBorder(Color(.systemBackground), lineWidth: 1.5)
                    }
                    .offset(x: 2, y: -2)
            }
        }
    }

    @ViewBuilder
    private var latencyPill: some View {
        if isPinging {
            ProgressView()
                .controlSize(.mini)
                .frame(width: 54, height: 26)
                .background(Color(.tertiarySystemFill), in: Capsule())
        } else if let ms = node.latencyMs {
            Button(action: onPing) {
                Text("\(ms) мс")
                    .font(.caption.weight(.medium))
                    .monospacedDigit()
                    .lineLimit(1)
                    .foregroundStyle(.white)
                    .padding(.horizontal, 10)
                    .frame(minWidth: 54, minHeight: 26, maxHeight: 26)
                    .background(Appearance.latencyColor(ms), in: Capsule())
            }
            .buttonStyle(PressScaleButtonStyle())
            .accessibilityLabel("Пинг \(node.name): \(ms) миллисекунд")
        } else {
            Button(action: onPing) {
                Text("Пинг")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 10)
                    .frame(minWidth: 54, minHeight: 26, maxHeight: 26)
                    .background(Color(.tertiarySystemFill), in: Capsule())
            }
            .buttonStyle(PressScaleButtonStyle())
            .accessibilityLabel("Проверить пинг \(node.name)")
        }
    }
}

private struct ConfigPreviewSheet: View {
    let node: ServerNode
    let configJSON: String

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                Text(configJSON)
                    .font(.system(.caption, design: .monospaced))
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .textSelection(.enabled)
                    .padding(16)
            }
            .navigationTitle(node.name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Копировать") {
                        UIPasteboard.general.string = configJSON
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Готово") { dismiss() }
                }
            }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }
}
