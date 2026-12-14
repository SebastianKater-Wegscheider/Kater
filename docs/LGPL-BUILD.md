# Kater mit lokal gebautem mpv und FFmpeg

Das Profil `--lgpl` baut Kater für iPhone, iPad, Apple TV und Mac mit AVPlayer und mpv. Es ist ein **technischer Kandidat für TestFlight**. Für eine Weitergabe fehlen noch die unten genannten Nachweise. Es gibt keinen Upload. Der bisherige [AVPlayer-Build](TESTFLIGHT.md) bleibt ohne Schalter verfügbar.

## Auf dem Mac bauen

Die geprüfte Kombination verwendet Xcode 27.2 (27B52) mit Geräte-SDKs, Swift 6.4.2, XcodeGen 2.49, Python 3, Git, NASM 3.02 und shaderc 2026.5 mit `glslc`. Der erste Lauf holt die festgelegten öffentlichen Quellen, Werkzeuge und Bibliotheken. Ausreichend freien Speicher für die nativen Zwischenprodukte und drei Release-Archive vorsehen. Keine Apple-Anmeldung erforderlich.

```sh
export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
python3 scripts/lgpl.py
python3 scripts/lgpl.py --check --test
python3 scripts/testflight.py --lgpl
```

- Der [Builder](../scripts/lgpl.py) lässt den SwiftPM-Cache des Entwicklungsprojekts in Ruhe. Er verwendet `.local/lgpl/MPVUI` und vergleicht den Arbeitsbaum mit dem festgelegten Commit plus [Kater-Patch](../scripts/lgpl/mpvui.patch). Unbekannte Änderungen stoppen den Lauf. Bei einem neuen Patch einen bestehenden Checkout sichern und den Arbeitsordner umbenennen. Die Werkzeuge werden gegen die Versionsliste geprüft.
- NASM und shaderc können aus Homebrew kommen. Für diese Versionen lassen sich Flaschen auch rein lokal entpacken. Falls Homebrew bereits neuere Versionen anbietet, die passenden älteren Werkzeuge beschaffen oder einen neuen, geprüften Pin erstellen.
- `--check` prüft den letzten nativen Build ohne erneute Kompilierung. `--test` benötigt eine Mac-Grafiksitzung und das Kommandozeilenprogramm FFmpeg mit libx264, dca und truehd zur Erzeugung des Testfilms. Der Test erzeugt und spielt eine lokale H.264-MKV mit DTS, TrueHD und SRT. Die Hilfsprogramme zur Erzeugung des Films werden nicht mitgeliefert.
- `--lgpl` im [Archivskript](../scripts/testflight.py) erzeugt das [separate Projekt](../testflight-lgpl.yml) in `.local/testflight/<UTC-Zeit>/Inputs/`. Die Apps beziehen MPVUI ausschließlich aus dem lokalen Paket in diesem Ordner. Der reguläre `Package.swift` im Projektstamm referenziert weiterhin das GPL-Entwicklungspaket. Es gibt keinen automatischen Download als Ersatz für das lokale Framework.
- Erneute Prüfung mit `python3 scripts/testflight.py --lgpl --verify "$ARCHIVE_DIR"`. Der Ordner muss die zugehörigen Eingaben enthalten. Die Geräteprofile enthalten keine Simulatoren. Der Build für macOS enthält arm64 und x86_64.

Optionale lokale Werkzeuginstallation für die oben genannten Homebrew-Versionen auf Apple Silicon

```sh
mkdir -p .local/lgpl/tools
for tool in nasm shaderc; do
  brew fetch --force-bottle "$tool" &&
    tar -xf "$(brew --cache --force-bottle "$tool")" -C .local/lgpl/tools
done
```

## Welche Formate lokal bleiben

Kater bietet Jellyfin die vorhandenen [MPV-Profile](../Sources/MediaCore/NativeFormats.swift) an. Bei erlaubter Originalwiedergabe bevorzugt die App kompatible Apple-Formate über AVPlayer. mpv kann etwa Matroska mit HEVC, DTS oder TrueHD und eingebetteten Untertiteln lokal abspielen. Die Voreinstellung `never` erlaubt bei Bedarf ein Umpacken ohne Neukodierung. Für einen strengen Test `directOnly` wählen und den AVPlayer-Zwang ausschalten. In Kater und im Jellyfin-Dashboard `DirectPlay` prüfen. `DirectStream` kann Umpacken bedeuten. Eine Transkodierung kostet zusätzliche Serverarbeit. Serverrechte, Bandbreite und die Geräteleistung bleiben Grenzen. Lokales Dekodieren sagt nichts über HDMI-Bitstream, Atmos oder Dolby Vision auf einem konkreten Gerät aus.

## Wie die Prüfung funktioniert

1. [MPVUI 0.11.0](https://github.com/LePips/MPVUI/tree/07a68c789fc33c33f1a1d8e8d090467594b7e859) behält die Apple-Ausgabe über AVFoundation. Die Swift-Oberfläche hat eine MIT-Lizenz. Für das native Rezept und die [AVFoundation-Änderungen](https://github.com/LePips/MPVUI/blob/0.11.0/Build/Patches/AVFOUNDATION_CREDITS.md) gelten zusätzliche Bedingungen.
2. [mpv 0.41.0](https://github.com/mpv-player/mpv/blob/41f6a645068483470267271e1d09966ca3b9f413/Copyright) wird mit `-Dgpl=false` gebaut. Der Test verlangt `HAVE_GPL 0`, die Apple-Ausgabe, VideoToolbox und prüft die Objektliste gegen bekannte GPL-Dateien. Der Schalter allein erteilt keine Lizenz.
3. [FFmpeg 9.0.2](https://github.com/FFmpeg/FFmpeg/blob/946fcce07b6dcd0331c8cc609192aeff5e1924f8/configure) verwendet `--disable-gpl --disable-nonfree --enable-version3`. Samba, das SMB-Protokoll und der Filter `delogo` entfallen. `config.h` muss LGPLv3 oder später melden. Die Komponentenprüfung umfasst alle angebotenen Audio- und Videodecoder sowie PGS, ASS, SRT, Matroska, MOV, MPEG-TS und HTTPS.
4. Der Linker fasst die statischen Eingaben in einem dynamischen `Libmpv.framework` zusammen. Die FFmpeg-Funktionen für Lizenz und Konfiguration bleiben intern erhalten. Ihre Zeichenketten werden zusammen mit den mpv-Optionen für jede Architektur im fertigen Framework geprüft. Der Archivtest kontrolliert außerdem den dynamischen Link, die Mach-O-UUIDs, die Datenschutzdatei und die mitgelieferten Lizenztexte. Diese sind in der App unter **Datenschutz in Kater → Open-Source-Lizenzen** erreichbar.

## Quellen und Austausch des Frameworks

Im Archivordner liegen die eingefrorenen App-Dateien in `Inputs/`, das Paket mit der lokalen Referenz in `Inputs/MPVUI/`, die Prüfsummen, Objektlisten und Konfigurationen in `Inputs/NativeEvidence/`. `PlayerSources/` enthält die Git-Archive der beiden Quellstände, das ursprüngliche MPVUI-Rezept mit den Apple-Patches, die Änderungen für Kater sowie die Prüfsummen. Der Swift-Paketgenerator im Originalrezept zeigt auf ein GPL-Downloadziel. Für die App nur das lokale Manifest in `Inputs/MPVUI/Package.swift` verwenden. Der App-Quelltext liegt neben den Archiven und ist bei der Weitergabe ebenfalls zu berücksichtigen. Vor einer Veröffentlichung alle Dateien auf private Inhalte und Rechte prüfen.

Für einen Austausch in einer privaten Arbeitskopie

1. `cd PlayerSources && shasum -a 256 -c SHA256SUMS` ausführen. Die Archive enthalten die ursprünglichen Stände. Nach dem Entpacken mit `tar -xzf MPVUI.tar.gz` das [festgelegte Rezept](../scripts/lgpl/mpvui.patch) über `(cd MPVUI && git apply --no-index ../lgpl/mpvui.patch)` anwenden. `Build/Inputs.lock.json` legt die Reihenfolge der Apple-Patches fest. Die Quellenarchive von mpv und FFmpeg dienen auch dem Abgleich mit den vom Builder bezogenen Commits.
2. Für eigene Änderungen eine weitere Patchdatei unter `Build/Patches/` hinzufügen und sie mit SHA-256 und Plattform `apple` am Ende der jeweiligen Patchliste eintragen. Im MPVUI-Verzeichnis `Build/mpvbuild doctor --bootstrap` und `Build/mpvbuild build --slices macos,ios,tvos` ausführen. Die gesperrten Werkzeuge müssen im Suchpfad des Rezepts liegen. Zusätzliche Verzeichnisse über `KATER_HOST_TOOLS` angeben.
3. In einer Kopie von `Inputs/` das Verzeichnis `MPVUI/Libmpv.xcframework` durch den Inhalt von `.build/mpvbuild/candidates/latest/Libmpv.xcframework.zip` ersetzen. Die lokale Paketreferenz bleibt bestehen. Das Projekt dort mit `xcodegen generate --spec testflight-lgpl.yml` neu erzeugen. Das jeweilige Scheme mit einer eigenen Kennung und eigenen Signiermitteln bauen. Das Prüfsystem für die offiziellen Kater-Archive soll absichtlich geänderte Frameworks zurückweisen.

Ein erfolgreicher lokaler Austausch ist nur ein Teil des Nachweises. [LGPLv3 § 4(d)(0)](https://spdx.org/licenses/LGPL-3.0-only.html) sieht geeignete Quellen der Bibliotheken und neu verknüpfbaren Anwendungscode vor. Für diesen Weg wollen wir die komplette baubare App liefern. Ein dynamisches Framework im signierten Paket erfüllt § 4(d)(1) nicht automatisch. Die Anforderungen an Installationsinformationen aus § 4(e) und [GPLv3 § 6](https://spdx.org/licenses/GPL-3.0-only.html) hängen vom konkreten Vertrieb ab. Eigene Schlüssel und Zertifikate bleiben privat.

## Vor dem Verteilen über TestFlight

- **Fremdcode vervollständigen.** Das Rezept verknüpft vorgefertigte Archive aus 19 Einträgen, teilweise plattformabhängig. Das Quellenpaket enthält bislang die Hauptprojekte und die Liste dieser Eingaben. Auch die exakten passenden Quellen, Lizenztexte, Urhebervermerke, Änderungen und ggf. Unterabhängigkeiten der Hilfsbibliotheken belegen. Die MIT-Lizenz von MPVUI und die Texte aus den beiden Hauptprojekten sind schon in der App. Die [FFmpeg-Checkliste](https://ffmpeg.org/legal.html) und die [Lizenzprüfung](PLAYER-LICENSES.md) abarbeiten.
- **Herkunft sichern.** Die Archive kommen aus 13 Build-Repositories. Beispielsweise bezieht [libuavs3d-build](https://github.com/mpvkit/libuavs3d-build/blob/1.2.1-fix/Sources/BuildScripts/XCFrameworkBuild/main.swift) den jeweils neuesten Stand und [libluajit-build](https://github.com/mpvkit/libluajit-build/blob/2.1.0-fix/Sources/BuildScripts/XCFrameworkBuild/main.swift) nennt den Zweig v2.1. Die Hashes der Binärdateien sichern die heruntergeladenen Bytes. Quellrevisionen separat belegen oder aus festgelegten Quellen selbst bauen. AVS3 wird von Kater aktuell keinem Server als Direct-Play-Format angekündigt. Diese Abhängigkeit könnte bei Bedarf entfallen.
- **Quellen bereitstellen.** Einen tatsächlich erreichbaren, versionsgebundenen Download und die Bauanleitung vor der ersten Weitergabe verlinken. Erneutes Linken, Debugging mit geänderter Bibliothek, Signieren und Installieren mit unabhängigen Mitteln testen. Apple-Verträge und Lizenzpflichten für den konkreten Vertriebsweg fachkundig bewerten. Die [MPL 2.0 für Kater](KATER-LICENSE.md) gilt für den eigenen Quellcode.
- **Vertrieb klären.** Die Angaben zu [Export und Verschlüsselung](https://developer.apple.com/help/app-store-connect/manage-app-information/overview-of-export-compliance/) für GnuTLS, OpenSSL und die tatsächlich eingebundenen Komponenten prüfen. Die Angabe des AVPlayer-Profils wird im Hybridprojekt entfernt. App-Datenschutzbericht einschließlich aller Paketmanifeste, Codec- und Patentrechte sowie Apples Validierung prüfen.
- **Geräte erproben.** iPhone, iPad, Apple TV und Mac mit gültigem HTTPS, echten Servern und Originaldateien testen. Neben Startzeit und Spuren auch PGS, HDR, Seek, AirPlay, Bild-in-Bild und Live-TV prüfen. Ein kompiliertes Gerätetarget allein belegt keine Wiedergabe.

## Lokaler Prüfstand vom 14. Dezember 2026

Die drei unsignierten Release-Archive für 0.1.0 (29) bestanden die lokale Prüfung. Jedes enthält eine bytegleiche Kopie des zugehörigen Frameworks. Die gemeinsame Eingabekennung lautet `479827b6bca1887d0ace67fefde23b7b6bc38e61179bceeef75a3d9433b32286`. Nach einem Update des Rezepts die Änderungen und neuen Prüfergebnisse vor dem Anpassen von `NATIVE_INPUTS` in [lgpl.py](../scripts/lgpl.py) überprüfen. Das vom Upstream-Werkzeug erzeugte URL-Feld in `Artifacts.lock.json` ist eine generierte Bezeichnung. Es gibt keinen veröffentlichten Download dieses Builds.

- Die Import-, Link- und Symbolprüfungen liefen für iOS und tvOS auf arm64 sowie macOS auf arm64 und x86_64. Alle 47 Apple-Patches ließen sich auf die gesicherten Quellarchive erneut anwenden. Der Archivprüfer wies die bisherige GPL-Bibliothek, eine manipulierte FFmpeg-Konfiguration und eine veränderte Kopie des unsignierten Frameworks zurück.
- Auf dem Apple-Silicon-Mac meldete `avcodec_license()` LGPL Version 3 oder später. Der lokale Wiedergabetest mit der Kater-Oberfläche von MPVSession bestand einschließlich erstem Bild, Untertiteltext, Wechsel von DTS zu TrueHD, Seek und weiterlaufender Wiedergabe. Die Core-Tests bestanden mit sieben übersprungenen optionalen Tests. Der Test misst keine hörbare Audioqualität.
- Eine separate, ad hoc signierte Mac-Test-App mit Kater-Sandbox und temporärem TLS-Zertifikat spielte das H.264/DTS-Muster vom lokalen HTTPS-Server ab und lehnte den falschen Hostnamen ab. Die Ad-hoc-Signaturen erfüllten die [Team-Prüfung der Hardened Runtime](https://developer.apple.com/library/archive/documentation/Security/Conceptual/CodeSigningGuide/Procedures/Procedures.html) nicht. Nur die Test-App wurde dafür ohne Hardened Runtime geprüft. Die Kater-Konfiguration behält den Schutz. Den Lauf mit einheitlicher Apple-Team-Signatur wiederholen.
