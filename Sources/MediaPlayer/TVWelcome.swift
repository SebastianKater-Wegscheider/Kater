#if os(tvOS)
    import MediaCore
    import SwiftUI

    /// Leave space above and between buttons for the native focus animation.
    struct TVWelcome: View {
        let manage: (Source?) -> Void
        var firstSetup = false
        @Environment(Library.self) private var library
        @Environment(\.dynamicTypeSize) private var typeSize

        var body: some View {
            if firstSetup {
                GeometryReader { space in
                    ScrollView {
                        HStack(spacing: 100) {
                            introduction
                            connections
                        }
                        .padding(.vertical, 40)
                        .frame(maxWidth: 1610, minHeight: space.size.height)
                        .frame(maxWidth: .infinity)
                    }
                    .scrollBounceBehavior(.basedOnSize)
                }
                .background {
                    LinearGradient(colors: [Color(white: 0.09), Color(white: 0.03)],
                        startPoint: .top, endPoint: .bottom)
                        .ignoresSafeArea()
                }
            } else {
                existingSetup
            }
        }

        private var introduction: some View {
            VStack(spacing: 24) {
                Image("KaterMark").renderingMode(.template).resizable().scaledToFit()
                    .frame(width: 224, height: 224)
                    .accessibilityHidden(true)
                Text("Welcome to Kater")
                    .font(.title2.bold())
                    .accessibilityAddTraits(.isHeader)
                Text("Choose your media server or set up live TV.")
                    .font(.callout)
                    .foregroundStyle(.primary.opacity(0.8))
                    .frame(maxWidth: 460)
                    .accessibilityIdentifier("welcome.introduction")
            }
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity)
        }

        private var connections: some View {
            VStack(spacing: 40) {
                sourceGroup("Library") {
                    sourceButton(.jellyfin, hint: "Server address")
                    sourceButton(.emby, hint: "Server address or code")
                    sourceButton(.plex, hint: "Sign in with a code")
                    ListeningSourceButton()
                    MusicSourceButton()
                }
                sourceGroup("Live TV") {
                    sourceButton(.playlist, hint: "Playlist URL")
                    sourceButton(.xtream, hint: "Sign-in details")
                }
                CloudSetupButton()
                PrivacyButton(title: "Privacy")
            }
            .frame(maxWidth: .infinity)
        }

        private func sourceGroup(_ heading: LocalizedStringKey, @ViewBuilder rows: () -> some View) -> some View {
            VStack(alignment: .leading, spacing: 18) {
                Text(heading)
                    .font(.headline)
                    .foregroundStyle(.primary.opacity(0.8))
                    .padding(.leading, 30)
                    .accessibilityAddTraits(.isHeader)
                rows()
            }
            .buttonStyle(TVRowStyle(inset: 30))
        }

        private func sourceButton(_ source: Source, hint: LocalizedStringKey) -> some View {
            let name = (source == .playlist ? Text("M3U playlist") : Text(verbatim: source.rawValue))
                .font(.headline.weight(.semibold))
            let detail = Text(hint).font(.body).foregroundStyle(.primary.opacity(0.74))
            return Button { manage(source) } label: {
                HStack(spacing: 20) {
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: 16) {
                            name.fixedSize()
                            Spacer(minLength: 0)
                            detail.fixedSize()
                        }
                        VStack(alignment: .leading, spacing: 6) {
                            name
                            detail
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .fixedSize(horizontal: false, vertical: true)
                    }
                    Image(systemName: "chevron.right").font(.caption.bold()).accessibilityHidden(true)
                }
                .frame(minHeight: 58)
            }
            .accessibilityIdentifier("welcome." + source.rawValue)
        }

        private var existingSetup: some View {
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
                                .buttonStyle(TVRowStyle())
                                .accessibilityIdentifier("welcome." + source.rawValue)
                            }
                            MusicSourceButton().buttonStyle(TVRowStyle(inset: 30))
                            ListeningSourceButton().buttonStyle(TVRowStyle(inset: 30))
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
            .contentShape(RoundedRectangle(cornerRadius: 24))
        }
    }
#endif
