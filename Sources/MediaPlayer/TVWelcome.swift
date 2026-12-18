#if os(tvOS)
    import MediaCore
    import SwiftUI

    /// Leave space above and between buttons for the native focus animation.
    struct TVWelcome: View {
        let manage: (Source?) -> Void
        @Environment(Library.self) private var library
        @Environment(\.dynamicTypeSize) private var typeSize

        var body: some View {
            GeometryReader { available in
                ScrollView {
                    VStack(spacing: 60) {
                        VStack(spacing: 24) {
                            if !typeSize.isAccessibilitySize {
                                HStack(spacing: 4) {
                                    Image("KaterMark")
                                        .renderingMode(.template)
                                        .resizable().scaledToFit()
                                        .frame(width: 108, height: 108)
                                    Text("Kater").font(.title.weight(.semibold))
                                }
                                .accessibilityElement(children: .combine)
                            }
                            VStack(spacing: 18) {
                                Text("What do you want to watch?")
                                    .font(.largeTitle.bold())
                                    .accessibilityAddTraits(.isHeader)
                                Text("Choose a source now. You can add more later.")
                                    .font(.body).foregroundStyle(.secondary)
                            }
                            .multilineTextAlignment(.center)
                            .fixedSize(horizontal: false, vertical: true)
                        }

                        VStack(spacing: 38) {
                            ForEach(Source.allCases) { source in
                                Button {
                                    manage(source)
                                } label: {
                                    row(source)
                                }
                                .buttonStyle(.plain)
                                .accessibilityIdentifier("welcome." + source.rawValue)
                            }
                            Button { library.showFiles = true } label: {
                                Label("Network Folders", systemImage: "server.rack")
                            }.accessibilityIdentifier("welcome.network")
                            Button { manage(nil) } label: {
                                Label("Profiles & Settings", systemImage: "person.crop.circle")
                            }.accessibilityIdentifier("welcome.settings")
                            PrivacyButton()
                        }
                    }
                    .frame(maxWidth: 1120)
                    .padding(.horizontal, 72)
                    .padding(.vertical, 40)
                    .frame(maxWidth: .infinity, minHeight: available.size.height)
                }
                .scrollBounceBehavior(.basedOnSize)
            }
        }

        private func row(_ source: Source) -> some View {
            let item: (icon: String, title: String, detail: String) =
                switch source {
                case .plex: ("film", "Plex", "Pair with a code and choose a server")
                case .emby: ("film", "Emby", "Films and series from your server")
                case .jellyfin: ("film", "Jellyfin", "Films and series from your server")
                case .playlist: ("list.bullet.rectangle", "M3U playlist", "Live TV from a playlist URL")
                case .xtream: ("tv", "Xtream Codes", "Live TV with a provider sign-in")
                }

            return HStack(spacing: 28) {
                Image(systemName: item.icon)
                    .font(.title2).frame(width: 64)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 6) {
                    Text(LocalizedStringKey(item.title)).font(.headline)
                    Text(LocalizedStringKey(item.detail)).font(.callout).foregroundStyle(.secondary)
                }
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 10)
                Image(systemName: "chevron.right")
                    .font(.callout.weight(.semibold)).foregroundStyle(.secondary)
                    .accessibilityHidden(true)
            }
            .padding(.horizontal, 36)
            .padding(.vertical, 20)
            .frame(minHeight: 128)
            .background(.primary.opacity(0.065), in: RoundedRectangle(cornerRadius: 24))
            .contentShape(RoundedRectangle(cornerRadius: 24))
        }
    }
#endif
