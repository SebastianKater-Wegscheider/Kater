# mpv und FFmpeg in Kater

Prüfstand 14. Dezember 2026 · Kater 0.1.0 · Technische Bestandsaufnahme für TestFlight und den App Store

**Stand für TestFlight.** Der [Hybrid-Build](LGPL-BUILD.md) mit dem eigenen LGPL-Profil setzt Variante A um. Das [AVPlayer-Projekt](../testflight.yml) bleibt als getrennte Variante ohne native Bibliotheken verfügbar. Die folgende Analyse unterscheidet den GPL-Entwicklungsbuild vom lokalen Kandidaten. Vor einer Weitergabe sind noch die unten genannten Nachweise nötig. Für den eigenen Quellcode gilt die [MPL 2.0](KATER-LICENSE.md). Diese technische Prüfung ersetzt keine rechtliche Beurteilung.

## Was heute im Entwicklungsbuild steckt

| Schicht | Befund und Nachweis |
| --- | --- |
| App | [Package.swift](../Package.swift) und [project.yml](../project.yml) binden MPVPlayback ein. [MPVSession](../Sources/MPVPlayback/MPVSession.swift) nutzt MPVUI mit der Ausgabe `.sampleBuffer`. Eine Lizenz für den gesamten Kater-Quellcode wurde noch nicht festgelegt. |
| Swift-Paket | [MPVUI 0.11.0](https://github.com/LePips/MPVUI/blob/0.11.0/Package.swift) ist in [Package.resolved](../Package.resolved) auf `07a68c789fc33c33f1a1d8e8d090467594b7e859` fixiert. Die [MIT-Lizenz](https://github.com/LePips/MPVUI/blob/0.11.0/LICENSE) des Wrappers erteilt keine pauschalen Rechte für die hinzugefügten Binärdateien. |
| Native Bibliothek | Das [Artefaktverzeichnis](https://github.com/LePips/MPVUI/blob/0.11.0/Build/Artifacts.lock.json) führt ein kombiniertes dynamisches Framework `Libmpv-GPL`. Der SHA-256-Sollwert des ZIP ist `e7a35bbc4bdf753b11724a6295130dad5757c867ce4a6732a80b19bdf8028eb5`. Der lokale Build-Report passt zum Fingerabdruck der nativen Eingaben. Er nennt 29 Komponenten für iOS und tvOS sowie 30 für macOS je Architektur, darunter avcodec, avformat, Libsmbclient, Libssl, Libcrypto und GnuTLS. |
| mpv | Version 0.41.0, [Revision 41f6a64](https://github.com/mpv-player/mpv/blob/41f6a645068483470267271e1d09966ca3b9f413/Copyright). Das [Build-Rezept](https://github.com/LePips/MPVUI/blob/0.11.0/Build/Sources/MPVBuildCore/Recipes/MPVRecipe.swift#L12) und die lokalen Binärdateien für iOS, tvOS und Mac zeigen `-Dgpl=true`. |
| FFmpeg | Version 9.0.2, [Revision 946fcce](https://github.com/FFmpeg/FFmpeg/blob/946fcce07b6dcd0331c8cc609192aeff5e1924f8/LICENSE.md). Die Kombination aus [--enable-gpl](https://github.com/LePips/MPVUI/blob/0.11.0/Build/Sources/MPVBuildCore/Recipes/NativeRecipe.swift#L219) und [--enable-version3](https://github.com/LePips/MPVUI/blob/0.11.0/Build/Sources/MPVBuildCore/Recipes/FFmpegFlags.swift#L25) ergibt laut [configure](https://github.com/FFmpeg/FFmpeg/blob/946fcce07b6dcd0331c8cc609192aeff5e1924f8/configure#L4839-L4846) GPL v3 oder später für diesen FFmpeg-Build. |
| Zusätzliche Funktionen | Das Rezept aktiviert `libsmbclient`, das Samba-Protokoll und den Filter `delogo`. Die [Abhängigkeiten im FFmpeg-Quellcode](https://github.com/FFmpeg/FFmpeg/blob/946fcce07b6dcd0331c8cc609192aeff5e1924f8/configure#L4134-L4174) verlangen dafür GPLv3 bzw. GPL. Kater benötigt beides für Jellyfin per HTTPS und die bisherigen TV-Quellen nicht. |

Die lokalen Belege liegen nach dem SwiftPM-Build unter `.build/checkouts/MPVUI/Build/` und `.build/artifacts/mpvui/Libmpv-GPL/Libmpv.xcframework/`. Bei Updates erneut mit `Inputs.lock.json`, `Artifacts.lock.json`, `build-record.json`, `SOURCE_NOTICES.txt` und dem fertigen Archiv vergleichen. Die FFmpeg-Einstufung folgt aus dem zugehörigen Build-Rezept. Eine unabhängige Reproduktion sämtlicher Binärdateien steht aus.

## Warum kostenlos und Open Source allein nicht genügen

Die [GPLv3](https://spdx.org/licenses/GPL-3.0-only.html) regelt unter anderem die Weitergabe kombinierter Werke, den zugehörigen Quellcode und zusätzliche Einschränkungen (§§ 5, 6 und 10). Für die direkt verknüpfte Hybrid-App ist die Reichweite des Copylefts zu klären. Bei [Apple](https://developer.apple.com/support/terms/apple-developer-program-license-agreement/) trägt der Anbieter die Verantwortung für die Vereinbarkeit der Fremdlizenzen mit den Vertragsbedingungen, der Signierung und dem Inhaltsschutz. Das gilt bereits für die Betaverteilung. Die [Apple-Standardlizenz](https://www.apple.com/legal/internet-services/itunes/dev/stdeula/) enthält eine Ausnahme für bestimmte Open-Source-Rechte. Ob sämtliche Rechte beim konkreten Vertrieb erhalten bleiben, ist damit noch offen.

Für den GPL-Build kämen belastbare zusätzliche Erlaubnisse aller betroffenen Rechteinhaber oder eine auf diesen Vertriebsweg geprüfte GPL-konforme Lösung infrage. Die Zustimmung des Wrapper-Autors allein deckt die gesamte Kette nicht ab. Deshalb den aktuellen Build vorerst lokal halten. Die [Lizenz für Kater](../NOTICE.md) ändert die Bedingungen der eingebundenen Komponenten nicht.

## Wie wir MPV erhalten können

### Variante A · Eigener LGPL-Build mit der vorhandenen Oberfläche

Der [Build-Leitfaden](LGPL-BUILD.md) dokumentiert die Umsetzung und offene Nachweise. Folgende Punkte dienen als Prüfliste für Updates.

1. Einen separaten Fork des festgeschriebenen MPVUI-Stands anlegen. Das [Modell](https://github.com/LePips/MPVUI/blob/0.11.0/Build/Sources/MPVBuildCore/Model.swift#L288) verlangt derzeit ein aktives GPL-Profil. Paketgenerator, Artefaktnamen, Prüfsummen, automatische Tests und das Modell gemeinsam auf ein eigenständiges Profil umstellen. Den Bestand im SwiftPM-Cache unverändert lassen.
2. mpv mit `-Dgpl=false` bauen. Alle kompilierten Dateien, Patches und mitgelieferten Ressourcen einzeln gegen [mpvs Lizenzhinweise](https://github.com/mpv-player/mpv/blob/41f6a645068483470267271e1d09966ca3b9f413/Copyright) prüfen. Die [AVFoundation-Herkunft](https://github.com/LePips/MPVUI/blob/0.11.0/Build/Patches/AVFOUNDATION_CREDITS.md) ist wichtig. Die [Lizenzänderung im zugrunde liegenden Fork](https://github.com/edde746/MPVKit/blob/b9e88e80657ec20ced3993c490d9e08b858d9bff/LICENSING.md) unterscheidet den älteren Stand `b8b922e` von späteren GPL-Änderungen. Auch die älteren Patches benötigen eine Einzelprüfung.
3. FFmpeg nach der [offiziellen Checkliste](https://ffmpeg.org/legal.html) mit `--disable-gpl --disable-nonfree` bauen. `--enable-libsmbclient`, `--enable-protocol=libsmbclient`, `--enable-filter=delogo` sowie das zugehörige Samba-Archiv aus allen Linkschritten und Eingabelisten entfernen. Mit GMP und den genannten LGPLv3-Patches zunächst LGPLv3 als Ziel prüfen. `--enable-version3` allein aktiviert kein GPL-Copyleft für die gesamte App.
4. Signierte Herkunft, reproduzierbare Quellen und Lizenztexte aller verbleibenden Komponenten sichern. TLS, Codec-/Patentrechte und [Exportfragen](https://developer.apple.com/help/app-store-connect/manage-app-information/overview-of-export-compliance) neu prüfen. Die Angabe für den reinen Apple-Build nicht übernehmen.
5. In CI die tatsächliche FFmpeg-Konfiguration, `avcodec_license()`, Build-Report und Link-Map gegen die erlaubten Bibliotheken prüfen. Jede Gerätearchitektur mit TLS, VideoToolbox, MKV, DTS/TrueHD, PGS, Spurwechsel, Seek, HDR, AirPlay und Bild-in-Bild testen. Bei Problemen kein automatischer Wechsel zu einem GPL-Artefakt.

### Variante B · MPVKit als Ausgangspunkt

Der geprüfte Tag [1.1.0-n9.0.2](https://github.com/mpvkit/MPVKit/tree/98c3453e252922e3136422da3fbb2e341ed9edc8) trennt die Produkte `MPVKit` und `MPVKit-GPL`. Der Hersteller bezeichnet das Standardprodukt als LGPLv3. Das [Rezept](https://github.com/mpvkit/MPVKit/blob/98c3453e252922e3136422da3fbb2e341ed9edc8/Sources/BuildScripts/XCFrameworkBuild/main.swift#L400-L404) setzt für den Standardpfad `-Dgpl=false` und aktiviert FFmpegs GPL-Option bedingt. Der [Paketgraph](https://github.com/mpvkit/MPVKit/blob/98c3453e252922e3136422da3fbb2e341ed9edc8/Package.swift) trennt Samba, enthält aber weiterhin eigene Kryptobibliotheken.

**Technischer Unterschied.** Der [MPVUI-Adapter](https://github.com/LePips/MPVUI/blob/0.11.0/Sources/Engine/MPVAppleSessionAdapter.swift) erwartet für unsere Sample-Buffer-Ausgabe einen speziellen Videoausgang und zusätzliche Optionen. Im [Patchsatz von MPVKit](https://github.com/mpvkit/MPVKit/tree/98c3453e252922e3136422da3fbb2e341ed9edc8/Sources/BuildScripts/patch/libmpv) fehlt dieser Video-Patch. Ein bloßer Austausch des Pakets würde zudem die Swift-Oberfläche von MPVUI entfernen. Für einen Versuch einen zweiten Adapter hinter `DirectFileSession` erstellen. Zunächst identische Testdateien mit beiden Implementierungen vergleichen. Geprüft wurde der Quellstand, kein lauffähiger Austausch.

## Vor der Auslieferung einer LGPL-Variante

- [ ] Die Pflichten aus [LGPLv3 § 4](https://spdx.org/licenses/LGPL-3.0-only.html) mit der konkret gewählten Lizenzversion abgleichen. Fremdcode sichtbar nennen, Lizenztexte und Copyright-Vermerke mitgeben sowie Änderung und Fehlersuche im zulässigen Umfang ermöglichen.
- [ ] Für signierte Apple-Bundles einen überprüfbaren Weg zum erneuten Linken mit einer geänderten Bibliothek vorsehen. Der Quellcode von Kater, alle benötigten Quellen, Patches, Buildwerkzeuge, Anleitungen und ggf. Objektdateien müssen zum konkreten Build passen. Ein dynamisches Framework im signierten Paket belegt die Austauschbarkeit allein noch nicht.
- [ ] Auf einem zweiten Mac mit eigener Signatur den Nachbau und den Austausch praktisch nachweisen. Erforderliche Installationsinformationen nach LGPLv3 § 4(e) und GPLv3 § 6 gesondert beurteilen. Niemals private Signaturschlüssel veröffentlichen.
- [ ] Vertragslage einschließlich TestFlight, Store und Lizenztexten fachkundig bewerten lassen. Erst danach die geprüfte Variante samt Versionsnachweisen in die Verteilung aufnehmen.
