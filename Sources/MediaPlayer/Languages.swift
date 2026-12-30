import MediaCore
import SwiftUI

/// Stable identifiers live in defaults. Translated labels never become keys for tabs,
/// favourite lists, audio preferences, or the user's Home order.
enum Languages {
    static let interfaceKey = "language.interface"
    static let metadataKey = "language.metadata"
    static let originalsKey = "language.originalTitles"

    static var supported: [String] {
        let localizations = Bundle.main.localizations.filter { $0 != "Base" }
        return localizations.isEmpty ? ["en"] : localizations.sorted()
    }

    static func interface(_ choice: String, preferred: [String] = Locale.preferredLanguages) -> String {
        if supported.contains(choice) { return choice }
        return Bundle.preferredLocalizations(from: supported, forPreferences: preferred).first ?? "en"
    }

    static func locale(_ code: String) -> Locale {
        #if KATER_IOS15
        return Locale(identifier: code)
        #else
        var components = Locale.Components(locale: .current)
        components.languageComponents = Locale.Language.Components(identifier: code)
        return Locale(components: components)
        #endif
    }

    static var current: Locale {
        locale(interface(UserDefaults.standard.string(forKey: interfaceKey) ?? ""))
    }

    static func name(_ code: String) -> String {
        Locale(identifier: code).localizedString(forIdentifier: code) ?? code
    }
}

#if !KATER_IOS15
struct LanguageContext: ViewModifier {
    @Environment(Library.self) private var library
    @Environment(\.locale) private var systemLocale
    @AppStorage(Languages.interfaceKey) private var interface = ""
    @AppStorage(Languages.metadataKey) private var metadata = ""
    @AppStorage(Languages.originalsKey) private var originals = false

    func body(content: Content) -> some View {
        let app = Languages.interface(interface)
        let language = metadata.isEmpty ? app : metadata
        let presentation = MediaLanguage(language: language, originalTitles: originals)
        content
            .environment(\.locale, interface.isEmpty && systemLocale.language.languageCode?.identifier == app
                ? systemLocale : Languages.locale(app))
            .onChange(of: presentation, initial: true) { _, value in library.configure(value) }
    }
}

#endif

struct LanguageSettings: View {
    @AppStorage(Languages.interfaceKey) private var interface = ""
    @AppStorage(Languages.metadataKey) private var metadata = ""
    @AppStorage(Languages.originalsKey) private var originals = false

    var body: some View {
        Form {
            Section {
                Picker("App language", selection: $interface) {
                    Text("Device language").tag("")
                    ForEach(Languages.supported, id: \.self) { code in
                        Text(verbatim: Languages.name(code)).tag(code)
                    }
                }.accessibilityIdentifier("language.interface")
            }
            Section {
                Picker("Metadata language", selection: $metadata) {
                    Text("Same as app").tag("")
                    ForEach(Languages.supported, id: \.self) { code in
                        Text(verbatim: Languages.name(code)).tag(code)
                    }
                }.accessibilityIdentifier("language.metadata")
                Toggle("Prefer original titles", isOn: $originals)
                    .accessibilityIdentifier("language.originals")
            } header: {
                Text("Library")
            } footer: {
                Text("Kater requests titles and descriptions in this language. If a translation is missing, it keeps the library text. Audio and subtitle preferences are independent.")
                    #if os(tvOS)
                        .foregroundStyle(.white.opacity(0.90)).font(.callout)
                    #endif
            }
        }
        #if !os(tvOS) && !KATER_IOS15
            .formStyle(.grouped)
        #endif
        .navigationTitle("Language")
    }
}

/// For labels assembled outside SwiftUI. Media names are always rendered verbatim.
extension Locale {
    func label(_ key: String) -> String {
        let id = Bundle.preferredLocalizations(from: Languages.supported, forPreferences: [identifier]).first ?? "en"
        guard let path = Bundle.main.path(forResource: id, ofType: "lproj"), let bundle = Bundle(path: path) else {
            return key
        }
        return bundle.localizedString(forKey: key, value: key, table: nil)
    }

    func season(_ season: Catalogue.Season) -> String {
        season.id == 0 ? label("Specials") : String(format: label("Season %lld"), Int64(season.id))
    }

    func runningTime(_ film: Film) -> String? {
        guard film.duration.isFinite, film.duration > 0, film.duration < 1e10 else { return nil }
        let minutes = max(1, Int((film.duration / 60).rounded()))
        #if KATER_IOS15
        let formatter = DateComponentsFormatter()
        formatter.unitsStyle = .abbreviated
        formatter.allowedUnits = [.hour, .minute]
        var calendar = Calendar.current
        calendar.locale = self
        formatter.calendar = calendar
        return formatter.string(from: Double(minutes * 60))
        #else
        return Duration.seconds(minutes * 60).formatted(.units(allowed: [.hours, .minutes], width: .narrow).locale(self))
        #endif
    }

    func detail(_ title: Catalogue.Title) -> String {
        guard title.series else {
            return [title.year.map(String.init), runningTime(title.artwork)].compactMap { $0 }.joined(separator: " · ")
        }
        let count = title.seasons.filter { $0.id != 0 }.count
        if count == 0 { return label("Specials") }
        return count == 1 ? label("1 season") : String(format: label("%lld seasons"), Int64(count))
    }
}
