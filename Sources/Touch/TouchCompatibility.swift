// SPDX-License-Identifier: MPL-2.0
import SwiftUI

// Only compiled into KaterTouch. Shared forms use a single push stack and
// labelled values. No path, split navigation or value-based links on iOS 15.
struct NavigationStack<Content: View>: View {
    @ViewBuilder let content: () -> Content

    var body: some View {
        NavigationView(content: content).navigationViewStyle(.stack)
            .touchReviewSize()
    }
}

struct LabeledContent<Value: View>: View {
    let title: LocalizedStringKey
    let content: Value

    init(_ title: LocalizedStringKey, @ViewBuilder content: () -> Value) {
        self.title = title
        self.content = content()
    }

    init(_ title: LocalizedStringKey, value: String) where Value == Text {
        self.init(title) { Text(verbatim: value) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.subheadline).foregroundColor(.secondary)
            content
        }.fixedSize(horizontal: false, vertical: true).accessibilityElement(children: .combine)
    }
}

struct ConnectionField: View {
    let title: LocalizedStringKey
    @Binding var text: String
    let prompt: LocalizedStringKey

    init(_ title: LocalizedStringKey, text: Binding<String>, prompt: LocalizedStringKey) {
        self.title = title
        _text = text
        self.prompt = prompt
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).foregroundColor(.secondary).font(.subheadline).accessibilityHidden(true)
            TextField(title, text: $text, prompt: Text(prompt)).accessibilityLabel(title)
        }
    }
}

extension Double {
    var timestamp: String { touchTime(self) }
}

extension MobilePicture: ObservableObject {}

struct CatalogueScrollView<Content: View>: View {
    @ViewBuilder let content: () -> Content

    var body: some View {
        ScrollView { content() }
    }
}
