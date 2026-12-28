import KyoShared
import SwiftUI
import UIKit

struct AddServerSheet: View {
    enum Mode: String, CaseIterable, Identifiable {
        case linkOrJSON
        case subscription

        var id: String { rawValue }
        var title: String {
            switch self {
            case .linkOrJSON: return "Ссылка или JSON"
            case .subscription: return "Подписка"
            }
        }
    }

    @Environment(VPNStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    @State private var mode: Mode
    @State private var rawInput = ""
    @State private var subName = ""
    @State private var subURL = ""
    @State private var isSubmitting = false
    @State private var localError: String?

    init(initialMode: Mode = .linkOrJSON) {
        _mode = State(initialValue: initialMode)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("Тип", selection: $mode) {
                        ForEach(Mode.allCases) { item in
                            Text(item.title).tag(item)
                        }
                    }
                    .pickerStyle(.segmented)
                }

                if mode == .linkOrJSON {
                    Section {
                        TextEditor(text: $rawInput)
                            .font(.system(.footnote, design: .monospaced))
                            .frame(minHeight: 150)
                            .writingToolsBehavior(.disabled)
                        Button("Вставить из буфера", systemImage: "doc.on.clipboard") {
                            if let clip = UIPasteboard.general.string {
                                rawInput = clip
                            }
                        }
                    } header: {
                        Text("Конфигурация")
                    } footer: {
                        Text("Поддерживаются vless://, vmess://, trojan://, ss://, hysteria2://, hy2://, tuic://, списки в base64 и готовый JSON sing-box.")
                    }
                } else {
                    Section("Подписка") {
                        TextField("Название (необязательно)", text: $subName)
                        TextField("https://example.com/sub", text: $subURL)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .keyboardType(.URL)
                            .writingToolsBehavior(.disabled)
                        Button("Вставить URL из буфера", systemImage: "doc.on.clipboard") {
                            if let clip = UIPasteboard.general.string {
                                subURL = clip
                            }
                        }
                    }
                }

                if let localError {
                    Section {
                        Text(localError)
                            .font(.footnote)
                            .foregroundStyle(Appearance.semanticRed)
                    }
                }
            }
            .navigationTitle("Добавить")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Отмена") { dismiss() }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        Task { await submit() }
                    } label: {
                        if isSubmitting {
                            ProgressView()
                        } else {
                            Text("Сохранить").fontWeight(.semibold)
                        }
                    }
                    .disabled(isSubmitting || (mode == .linkOrJSON ? rawInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty : subURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty))
                }
            }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }

    private func submit() async {
        localError = nil
        isSubmitting = true
        defer { isSubmitting = false }

        do {
            if mode == .linkOrJSON {
                _ = try store.importNodes(from: rawInput)
            } else {
                _ = try await store.addSubscription(name: subName, urlString: subURL)
            }
            dismiss()
        } catch {
            localError = error.localizedDescription
        }
    }
}
