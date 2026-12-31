// SPDX-License-Identifier: MPL-2.0
#if !KATER_IOS15
    import SwiftUI

    extension Array {
        /// Keep row identity and offsets without copying an entire guide.
        /// EnumeratedSequence only supports random access on recent systems.
        var indexedRows: some RandomAccessCollection<(offset: Int, element: Element)> {
            indices.lazy.map { (offset: $0, element: self[$0]) }
        }
    }

    extension View {
        /// Preserve the system's native focus, keyboard and accessibility
        /// behaviour on every OS, including systems that predate glass.
        @ViewBuilder
        func playbackButtonStyle(prominent: Bool = false) -> some View {
            if #available(macOS 26, tvOS 26, iOS 26, *) {
                if prominent { buttonStyle(.glassProminent) }
                else { buttonStyle(.glass) }
            } else {
                if prominent { buttonStyle(.borderedProminent) }
                else { buttonStyle(.bordered) }
            }
        }

        @ViewBuilder
        func openingIndicatorBackground() -> some View {
            if #available(macOS 26, tvOS 26, iOS 26, *) {
                glassEffect(.regular, in: Capsule())
            } else {
                background(.regularMaterial, in: Capsule())
            }
        }
    }
#endif
