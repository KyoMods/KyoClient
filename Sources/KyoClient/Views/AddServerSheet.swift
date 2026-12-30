// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 KyoMods

import KyoShared
import SwiftUI

struct AddServerSheet: View {
    enum Mode: String, CaseIterable, Identifiable {
        case link
        case subscription

        var id: String { rawValue }
        var title: String {
            switch self {
            case .link: return "Ссылка"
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

    init(initialMode: Mode = .link) {
        _mode = State(initialValue: initialMode)
    }

    private var canSubmit: Bool {
        if mode == .link {
            return !rawInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }
        return !subURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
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

                if mode == .link {
                    Section {
                        TextEditor(text: $rawInput)
                            .font(.subheadline)
                            .frame(minHeight: 130)
                            .writingToolsBehavior(.disabled)
                    } header: {
                        Text("Ссылка")
                    } footer: {
                        Text("Вставьте ссылку доступа или конфигурацию.")
                    }
                } else {
                    Section("Подписка") {
                        TextField("Название", text: $subName)
                        TextField("https://", text: $subURL)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .keyboardType(.URL)
                            .writingToolsBehavior(.disabled)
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
                            Text("Добавить").fontWeight(.semibold)
                        }
                    }
                    .disabled(isSubmitting || !canSubmit)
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
            if mode == .link {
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
