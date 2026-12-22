#if os(iOS)
    import MediaCore
    import SwiftUI

    extension Playback {
        var canBrowsePortraitChannels: Bool {
            canStep && displayedChannel?.replayTitle == nil && secondChannel == nil && multiviewIssue == nil
        }
    }

    /// The guide owns the order. Scrolling here never changes the playback selection.
    struct PortraitChannelList: View {
        @Environment(Playback.self) private var playback
        @Environment(Library.self) private var library
        @State private var channels: [Channel] = []

        var body: some View {
            let selected = playback.displayedChannel?.id
            ScrollViewReader { reader in
                List(channels) { channel in
                    let current = channel.id == selected
                    Button {
                        guard !current, let account = library.account(for: channel) else { return }
                        playback.queueChannel(channel, account: account)
                    } label: {
                        PortraitChannelLabel(channel: channel, selected: current)
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(current ? .isSelected : [])
                    .accessibilityIdentifier("portrait.channel." + channel.name)
                    .listRowBackground(current ? Color.white.opacity(0.14) : Color.clear)
                }
                .listStyle(.plain)
                .scrollContentBackground(.hidden)
                .overlay {
                    if channels.isEmpty { Text("No matching channels").foregroundStyle(.secondary) }
                }
                .task(id: library.stations.revision) {
                    channels = playback.channelOrder.ordered(in: library.stations)
                    await Task.yield()
                    if !Task.isCancelled, let id = playback.displayedChannel?.id {
                        reader.scrollTo(id, anchor: .center)
                    }
                }
                .onChange(of: selected) { _, id in
                    // Leave a tapped row in place. Only scroll as far as a step requires.
                    if let id { reader.scrollTo(id) }
                }
            }
        }
    }

    private struct PortraitChannelLabel: View {
        @Environment(\.dynamicTypeSize) private var type
        let channel: Channel
        let selected: Bool

        var body: some View {
            TimelineView(.periodic(from: .now, by: 30)) { tick in
                let current = channel.current(at: tick.date)
                let large = type.isAccessibilitySize
                HStack(spacing: 12) {
                    if !large { StationMark(channel: channel) }
                    VStack(alignment: .leading, spacing: 3) {
                        Text(verbatim: channel.name).font(.headline).lineLimit(large ? nil : 2)
                        if let current {
                            Text(verbatim: current.title).font(.subheadline)
                                .foregroundStyle(.secondary).lineLimit(large ? nil : 1)
                            if large {
                                Text("Until \(Text(current.end, style: .time))").font(.subheadline)
                            }
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    if !large, let current {
                        Text(current.end, style: .time).font(.caption.monospacedDigit())
                            .foregroundStyle(.secondary).fixedSize()
                    }
                    Image(systemName: "checkmark.circle.fill")
                        .opacity(selected ? 1 : 0).accessibilityHidden(true)
                }
                .multilineTextAlignment(.leading)
                .frame(minHeight: 46)
                .contentShape(Rectangle())
            }
        }
    }
#endif
