# Kater über TestFlight verteilen

Für die Beta mit Direct Play gibt es ein [eigenes Profil mit mpv und FFmpeg](LGPL-BUILD.md). Es wird mit `python3 scripts/lgpl.py` und anschließend `python3 scripts/testflight.py --lgpl` gebaut. Vor der Weitergabe sind noch Lizenz-, Export- und Gerätetests offen.

Die folgende Anleitung beschreibt den **AVPlayer-Standardbuild KaterTestFlight.xcodeproj**. Das [Entwicklungsprojekt](../project.yml) bleibt bei AVPlayer und MPV. Die [TestFlight-Konfiguration](../testflight.yml) erzeugt eine eigene App mit AVPlayer und MediaCore. Beide Projekte enthalten gleichnamige Schemes. Vor dem Archivieren im Fenstertitel das Projekt kontrollieren.

| Scheme | Geräte | Kennung im Verteilungsprojekt |
| --- | --- | --- |
| KaterMobile | iPhone und iPad ab iOS bzw. iPadOS 26 | `cloud.kater.player` |
| KaterTV | Apple TV ab tvOS 26 | `cloud.kater.player` |
| KaterMac | Mac ab macOS 26 | `cloud.kater.player` |

## Lokal ohne Apple-Team

Voraussetzungen sind ein Mac, vollständiges Xcode mit passender Swift-Version und installierten Plattformen, XcodeGen und Python 3. Getestet mit Xcode 27.2 und XcodeGen 2.49. Die Verteilung löst keine externen Swift-Pakete auf. Das optionale Werkzeug für die Testmedien benötigt lokal FFmpeg.

```sh
python3 scripts/testflight.py
```

Der [Archivlauf](../scripts/testflight.py) kopiert die benötigten Quellen und Konfigurationen einmal nach `.local/testflight/<UTC-Zeit>/Inputs/`. Dort erzeugt er das Projekt, baut drei unsignierte Release-Archive für Geräte, prüft sie und speichert Protokolle und `report.json`. Der Bericht enthält die Version, Buildnummer, Revision, Architektur, SDK und SHA-256 des jeweiligen Programms. Der Zusatz `-modified` steht für lokale Änderungen. Der Eingabeordner enthält Quellcode. Den gesamten Ordner privat halten.

Ein vorhandenes Verzeichnis kann erneut geprüft werden. Für `ARCHIVE_DIR` den gemeinsamen Ordner der drei Archive angeben.

```sh
python3 scripts/testflight.py --verify "$ARCHIVE_DIR"
```

Für die Arbeit in Xcode im Projektstamm ausführen. Änderungen am Projekt dauerhaft in den YAML-Dateien hinterlegen. XcodeGen überschreibt die generierten Projektdateien beim nächsten Lauf.

```sh
xcodegen generate --spec testflight.yml
open KaterTestFlight.xcodeproj
```

### Umfang der Beta

- Jellyfin, M3U, XMLTV und Xtream Codes bleiben verfügbar. MP4 mit H.264 und AAC ist das Referenzformat. Bei MKV kann Jellyfin geeignete Spuren als HLS neu verpacken. DTS und TrueHD können eine explizit erlaubte Tonkonvertierung erfordern. Direkte MPV-Wiedergabe, eingebettete PGS-Untertitel über MPV und CarPlay auf dem Gerät entfallen. [Lizenzanalyse und Optionen für MPV](PLAYER-LICENSES.md)
- [PrivacyInfo.xcprivacy](../Config/PrivacyInfo.xcprivacy) nennt eigene Einstellungen und den Zeitstempel im app-eigenen Bildcache. Die [API-Gründe](https://developer.apple.com/documentation/bundleresources/app-privacy-configuration/nsprivacyaccessedapitypes/nsprivacyaccessedapitype) und den Datenschutzbericht beim Hinzufügen von Funktionen neu prüfen. „Datenschutz in Kater“ ist vor der ersten Anmeldung und über die Quellen bzw. TV-Einstellungen erreichbar. Apple kann in TestFlight selbst Feedback und Diagnosen verarbeiten.
- [Mobil](../Config/DistributionMobile.plist) bleibt die Hintergrundwiedergabe aktiv. Für alle Geräte gilt die enge Ausnahme für lokale Netze. Für externe Server HTTPS mit vertrauenswürdigem Zertifikat verwenden. Öffentliche HTTP-Streams können scheitern. Die [Mac-Sandbox](../Config/DistributionMac.entitlements) erlaubt Verbindungen zu den gewählten Quellen und den an 127.0.0.1 gebundenen [TV-Relay](../Sources/MediaCore/LiveRelay.swift).
- [ITSAppUsesNonExemptEncryption](https://developer.apple.com/documentation/bundleresources/information-property-list/itsappusesnonexemptencryption) ist für diese Variante auf `false` gesetzt. Die geprüfte Konfiguration nutzt Systemfunktionen wie CryptoKit, Security und TLS. Vor der ersten Einreichung die [Export-Einstufung](https://developer.apple.com/help/app-store-connect/reference/app-information/export-compliance-documentation-for-encryption/) bestätigen. Bei neuen Bibliotheken oder eigener Kryptografie neu beurteilen.
- Der lokale Mac-Build verwendet weiterhin `cloud.kater.player.mac`. Die neue Sandbox hat eigenen App-Speicher. Eine Übernahme von Anmeldungen, Favoriten oder Fortschritt ist nicht zugesichert. Der Keychain-Dienstname ist im Quellcode derselbe. Zuerst mit einem separaten Testkonto prüfen, ob die bisherige Installation unbeeinflusst bleibt. iOS und tvOS verwenden bereits dieselbe Kennung wie die Beta. Lokale Builds und TestFlight können einander ersetzen.

### Lokaler Prüfnachweis vom 14. Dezember 2026

Für Version 0.1.0 (27) ließen sich alle drei Gerätearchive ohne Signierung erstellen. Die Prüfungen fanden die gemeinsame Kennung, das Manifest und die lokalisierten Netzwerkhinweise. Die Kontrolle des Paketgraphen, der Inhalte und der verknüpften Programme fand keine MPV- oder FFmpeg-Bibliothek. Beide absichtlich veränderten Testkopien wurden zurückgewiesen, eine mit einem zusätzlichen Framework und eine mit einer erweiterten Netzwerkausnahme.

Die lokale Testsuite bestand 88 Tests, darunter [avOnlyDistributionNeverFallsBackToMPV](../Tests/MediaCoreTests/NativePlaybackTests.swift). Ein separat ad hoc signiertes Mac-Testprogramm mit dem MediaCore des Archivs und den Sandbox-Rechten der App lud die zwei Testsender einschließlich aktuellem Guide. AVFoundation meldete beide HLS-Listen als abspielbar. Der Relay lieferte aus MPEG-TS eine HLS-Playlist über die Loopback-Adresse. Diese Prüfung erfasst weder die komplette Benutzeroberfläche noch Wiedergabequalität, Signierung durch Apple, Gerätewechsel oder App Review.

## Sobald das Apple-Team verfügbar ist

1. Im [Apple Developer Program](https://developer.apple.com/programs/enroll/) die passende Person oder Organisation auswählen und Verträge prüfen. Im richtigen Team die Verfügbarkeit von `cloud.kater.player` und dem Namen „Kater“ prüfen. Eine explizite App-ID und [einen Eintrag für iOS, macOS und tvOS](https://developer.apple.com/help/app-store-connect/create-an-app-record/add-a-new-app/) anlegen. Vorschlag für die SKU ist `KATER-001`. Bei einem Kennungswechsel vor dem ersten Upload auch die Prüfungen im Skript anpassen.
2. In Xcode unter „Signing & Capabilities“ das Team für die App-Targets festlegen. Automatische Signierung ist vorbereitet. Geräteinstallation und die benötigten Profile prüfen. Die lokale Vorschau ist unsigniert. Für die Verteilung mit Team neu archivieren.
3. Pro Scheme ein generisches Geräteziel oder „Any Mac“ wählen und „Product → Archive“ ausführen. Alternativ kann das Skript bereits eingerichtete Signierprofile verwenden. Das Beispiel nimmt eine noch freie Buildnummer 28 an. Beim nächsten Upload weiterzählen. Die Versionswerte kommen aus [project.yml](../project.yml).

   ```sh
   python3 scripts/testflight.py --team "$APPLE_TEAM_ID" --build-number 28
   ```

4. Die signierten `.xcarchive`-Dateien im Organizer öffnen. Team, Version, Buildnummer und Datenschutzbericht kontrollieren. Über „Validate App“ und [„Distribute App → App Store Connect“](https://developer.apple.com/documentation/xcode/distributing-your-app-for-beta-testing-and-releases) validieren und hochladen. Für spätere externe Tests die reguläre App-Store-Connect-Verteilung wählen. „TestFlight Internal Only“ ist auf das eigene Team beschränkt. Das Skript führt keinen Upload aus.
5. In [App Store Connect](https://appstoreconnect.apple.com/) die Verarbeitung abwarten, Exportfragen beantworten und unter TestFlight eine interne Gruppe erstellen. Je Gerät den passenden Build hinzufügen. Vor der ersten Einladung eine Folge auf dem iPhone starten und auf dem Apple TV fortsetzen. Auf dem Mac erneut anmelden, die App beenden und wieder öffnen. Mit der Fernbedienung Quelle und Untertitel wechseln. Den [Feldtest](FIELD-TEST.md) mit einem zweiten Konto wiederholen.
6. Für [externe Tests](https://developer.apple.com/help/app-store-connect/test-a-beta-version/invite-external-testers/) die [Testinformationen](https://developer.apple.com/help/app-store-connect/test-a-beta-version/provide-test-information/) und den folgenden Demo-Zugang hinterlegen. Gruppe erstellen, Builds zur Beta-Prüfung hinzufügen und nach Freigabe zunächst per E-Mail einladen. [TestFlight-Builds](https://developer.apple.com/help/app-store-connect/test-a-beta-version/testflight-overview/) sind bis zu 90 Tage testbar. Bei einem Fehler die Verteilung stoppen und einen geprüften früheren Build auswählen, sofern noch verfügbar. Ein Downgrade stellt keine alten Daten wieder her.

## Demo für Apple vorbereiten

```sh
python3 scripts/review-media.py
```

Das [Skript](../scripts/review-media.py) erstellt in `.local/testflight/review-media/` zwei synthetische Folgen à 150 Sekunden mit Testbild und leisem Ton, deutsche und englische SRT-Dateien sowie zwei endliche HLS-Beispiele mit M3U und XMLTV. FFmpeg läuft dabei auf dem Entwicklungsrechner. Es wird keine Bibliothek ins App-Paket kopiert. Den Programmführer kurz vor dem Review neu erzeugen, da er rund 14 Tage abdeckt.

1. Nur den Unterordner `Shows` in eine getrennte Jellyfin-Testbibliothek aufnehmen. Internet-Metadaten für die Testreihe deaktivieren. Ein eingeschränktes Testkonto mit Zugriff nur auf diese Medien einrichten. Prüfen, ob Jellyfin nach einer Pause bei 01:00 die Folge zum Fortsetzen anbietet.
2. Nur den Inhalt von `TV` auf einem für die Prüfung zugänglichen HTTPS-Host bereitstellen. `channels.m3u` verweist relativ auf die HLS-Listen und `guide.xml`. Die HLS-Listen enthalten kurze Beispielprogramme. Sie testen den Bedienablauf, keine Dauerübertragung. MIME-Typen für M3U8 und TS kontrollieren.
3. Für Xtream Codes einen eigenständigen autorisierten Testzugang mit denselben Beispielen bereitstellen. Das Skript erstellt keinen Xtream-Dienst. Den lokalen Entwicklungsserver aus `scripts/provider.py` im lokalen Testnetz belassen.
4. Zugänge von außerhalb des eigenen Netzes prüfen. Echte Zugangsdaten nur im privaten Review-Bereich hinterlegen. Erreichbarkeit während der Prüfung sicherstellen, anschließend Testzugänge erneuern oder deaktivieren. Keine persönlichen Bibliotheken oder internen Logs veröffentlichen.

## Texte für App Store Connect

Vor der externen Einladung fehlen die echte Feedback-Adresse, Name, Telefonnummer und E-Mail der Kontaktperson, die Demo-URLs und die Testzugänge. Die nachfolgenden Formulierungen beziehen sich auf die AVPlayer-Variante. Für die spätere Store-Seite eine öffentliche, anbieterspezifische Datenschutzerklärung mit Kontakt und Support-URL ergänzen.

### Beta-Beschreibung · Deutsch

Kater spielt deine Jellyfin-Mediathek und Live-TV aus deinen eigenen M3U- oder Xtream-Quellen auf iPhone, iPad, Apple TV und Mac. Du kannst Folgen auf einem anderen Gerät fortsetzen, Untertitel wechseln und deine Lieblingssender im Programmführer finden. Du brauchst eine eigene, autorisierte Quelle. Die Beta verwendet Apples Player. Bei manchen Dateiformaten muss Jellyfin die Medien neu verpacken oder konvertieren.

### Beta description · English

Kater plays your Jellyfin library and live TV from your own M3U or Xtream sources on iPhone, iPad, Apple TV and Mac. Continue an episode on another device, switch subtitles and find favourite channels in the guide. Bring a source you have permission to use. This beta uses Apple's player. Some formats require Jellyfin to repackage or convert the media.

### Was soll getestet werden?

Starte eine Folge, wechsle Ton und Untertitel und pausiere nach etwa einer Minute. Setze sie mit demselben Jellyfin-Konto auf einem zweiten Gerät fort. Stimmen Position, Sprache und Untertitel? Wechsle bei Live-TV mehrmals den Sender und öffne danach wieder den Programmführer. Melde Gerät, Systemversion, Build, Schritte und Ergebnis. Lass Zugangsdaten, Serveradressen, Playlist-Links und private Medien aus deinem Feedback weg.

### What to test

Start an episode, change the audio or subtitles and pause after about a minute. Resume with the same Jellyfin account on a second device. Check the position, audio and subtitles. Switch live channels several times and return to the guide. Include the device, OS version, build, steps and result in your feedback. Please omit credentials, server addresses, playlist links and private media.

### Private review notes · English

Replace the bracketed fields before submitting. Provide the review username and password in the sign-in fields.

> Kater plays media from sources the user connects. It does not sell subscriptions or supply a channel catalogue. For review, choose Jellyfin, enter [Jellyfin HTTPS URL] and sign in with the review credentials. Open Kater Lab, play episode 1 and select an English or German subtitle. Pause at 01:00 and return to Home to resume.
>
> For the live TV interface, add [HTTPS URL ending in channels.m3u] as an M3U playlist. Open Live TV and switch between Kater Lab 1 and Kater Lab 2. The review feeds are short, synthetic HLS samples with a programme guide. To test Xtream Codes, use [review endpoint and separate test credentials]. All samples are provided for review.
