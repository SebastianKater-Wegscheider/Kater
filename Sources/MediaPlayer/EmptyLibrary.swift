// SPDX-License-Identifier: MPL-2.0
#if os(iOS)
import MediaCore
import SwiftUI

/// Returning profiles keep the normal source editor and its Back path to Sources.
struct EmptyLibrary: View {
    @Environment(Library.self) private var library
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var addingAudiobookshelf = false
    let manage: (Source?) -> Void

    var body: some View {
        NavigationStack {
            GeometryReader { viewport in
                ScrollView {
                    VStack(spacing: 0) {
                        Image("KaterMark")
                            .resizable().scaledToFit()
                            .frame(width: 132, height: 132)
                            .accessibilityHidden(true)
                        Text("No sources connected")
                            .font(.title.bold())
                            .accessibilityAddTraits(.isHeader)
                            .accessibilityIdentifier("empty.title")
                        actions.padding(.top, 36)
                    }
                    .multilineTextAlignment(.center)
                    .padding(24)
                    .frame(maxWidth: .infinity, minHeight: viewport.size.height)
                }
                .scrollBounceBehavior(.basedOnSize)
            }
            .background(Color(uiColor: .systemGroupedBackground).ignoresSafeArea())
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Profiles & Settings", systemImage: "gearshape") { manage(nil) }
                }
            }
        }
        .sheet(isPresented: $addingAudiobookshelf) {
            NavigationStack {
                ListeningConnection(audio: library.listening, standalone: true) {
                    addingAudiobookshelf = false
                }
            }
        }
    }

    private var actions: some View {
        VStack(spacing: 12) {
            Menu {
                Section("Media Libraries") {
                    ForEach(Source.allCases.filter(\.isMediaServer)) { source in
                        Button(LocalizedStringKey(source.rawValue)) { manage(source) }
                    }
                    Button("Audiobookshelf") { addingAudiobookshelf = true }
                }
                Section("Live TV") {
                    Button("M3U playlist") { manage(.playlist) }
                    Button("Xtream Codes") { manage(.xtream) }
                }
            } label: {
                Label("Add source", systemImage: "plus").frame(maxWidth: .infinity)
            }
            .menuOrder(.fixed)
            .buttonStyle(.borderedProminent)
            .accessibilityIdentifier("empty.add")
            Button { library.showFiles = true } label: {
                Text("Files & Folders").frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered)
        }
        .font(.headline)
        .buttonBorderShape(.capsule)
        .controlSize(.large)
        .frame(maxWidth: typeSize.isAccessibilitySize ? 420 : 266)
    }
}
#endif
