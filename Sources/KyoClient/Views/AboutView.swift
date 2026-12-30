// SPDX-License-Identifier: AGPL-3.0-or-later
// Copyright (C) 2026 KyoMods

import SwiftUI

struct AboutView: View {
    let iconManager: AppIconManager

    @Environment(\.openURL) private var openURL
    @AppStorage(Appearance.tintKey) private var tintHex = Appearance.defaultTintHex

    static let githubURL = URL(string: "https://github.com/KyoMods/KyoClient")!
    static let issuesURL = URL(string: "https://github.com/KyoMods/KyoClient/issues/new")!

    private struct Credit: Identifiable {
        let name: String
        let role: String
        let githubUser: String
        let url: URL
        var id: String { "\(githubUser)-\(name)" }
        var avatarURL: URL { URL(string: "https://github.com/\(githubUser).png")! }
    }

    private let credits: [Credit] = [
        .init(name: "nurssssky", role: "Разработчик", githubUser: "nurssssky", url: URL(string: "https://github.com/nurssssky")!),
        .init(name: "KyoMods", role: "KyoClient", githubUser: "KyoMods", url: URL(string: "https://github.com/KyoMods/KyoClient")!),
        .init(name: "sing-box", role: "Туннель", githubUser: "SagerNet", url: URL(string: "https://github.com/SagerNet/sing-box")!),
        .init(name: "Xray", role: "Туннель", githubUser: "XTLS", url: URL(string: "https://github.com/XTLS/Xray-core")!),
    ]

    private var versionText: String {
        let short = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0.0"
        let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "1"
        return "Версия \(short) (\(build))"
    }

    var body: some View {
        Form {
            Section {
                VStack(spacing: 8) {
                    KyoClientIconThumbnail(
                        icon: iconManager.selected,
                        image: iconManager.image(for: iconManager.selected),
                        size: 72
                    )
                    .padding(.bottom, 2)

                    Text("KyoClient")
                        .font(.largeTitle.bold())
                        .foregroundStyle(Appearance.color(hex: tintHex))

                    Text(versionText)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 6)
            }
            .listRowBackground(Color.clear)

            Section("Авторы и проекты") {
                ForEach(credits) { credit in
                    Button {
                        openURL(credit.url)
                    } label: {
                        HStack(spacing: 12) {
                            AsyncImage(url: credit.avatarURL) { phase in
                                switch phase {
                                case .success(let image):
                                    image.resizable().scaledToFill()
                                default:
                                    Circle()
                                        .fill(Color(.tertiarySystemFill))
                                        .overlay {
                                            Image(systemName: "person.fill")
                                                .font(.callout)
                                                .foregroundStyle(.secondary)
                                        }
                                }
                            }
                            .frame(width: 40, height: 40)
                            .clipShape(Circle())
                            .overlay {
                                Circle().strokeBorder(.separator.opacity(0.4), lineWidth: 0.5)
                            }

                            VStack(alignment: .leading, spacing: 2) {
                                Text(credit.name)
                                    .font(.body.weight(.medium))
                                    .foregroundStyle(.primary)
                                Text(credit.role)
                                    .font(.subheadline)
                                    .foregroundStyle(.secondary)
                            }

                            Spacer(minLength: 8)

                            Image(systemName: "arrow.up.right")
                                .font(.footnote.weight(.semibold))
                                .foregroundStyle(.secondary.opacity(0.65))
                        }
                        .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                }
            }

            Section("Ссылки") {
                Button {
                    openURL(Self.githubURL)
                } label: {
                    Label("GitHub", systemImage: "safari")
                }
                Button {
                    openURL(Self.issuesURL)
                } label: {
                    Label("Сообщить о проблеме", systemImage: "exclamationmark.bubble")
                }
            }
        }
        .navigationTitle("О приложении")
        .navigationBarTitleDisplayMode(.inline)
    }
}
