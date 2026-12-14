# Kater · Eine Mediathek für alle Quellen

**Als Erstes** den heutigen Speicherstand mit künstlichen Testdaten nachbilden (A2). Dann zwei Jellyfin-Verbindungen mit identischen Medien-IDs gleichzeitig betreiben (B1–B6). Die Geräteprüfung der Alpha und die Prüfung der Player-Lizenzen können parallel laufen.

**Ziel für den letzten Test** · Zwei Jellyfin-Server, Emby, Plex, ein NAS über SMB, Nextcloud über WebDAV und zwei IPTV-Anbieter sind gleichzeitig verbunden. Ein Film mit mehreren Fassungen erscheint einmal. Ich starte auf dem iPhone, pausiere bei 18:42 und schaue auf dem Apple TV weiter. Fällt ein Server aus, bleiben alle anderen Quellen bedienbar. Auf dem Mac kann ich direkt zum Lieblingssender wechseln.

Dieser Plan führt vom [privaten Alpha-Test](ALPHA.md) bis zur Veröffentlichung und zum Ausbau der Integrationen. Er vergleicht **Quellen und Dienste** mit [Infuse](https://firecore.com/infuse). Die [Player-Tests](docs/PLAYBACK.md) und die [Analyse der Wiedergabefunktionen](docs/PLAYER-RESEARCH.md) behandeln Formate und Decoder separat. Kater bleibt kostenlos, quelloffen und ohne eigenes Pflichtkonto. YouTube bleibt vorerst außerhalb des Plans.

## Reihenfolge

| Etappe | Ergebnis | Baut auf |
| --- | --- | --- |
| [A · Ausgangslage](#a-ausgangslage) | Vergleichbare Tests, private Alpha, geklärter Vertriebsweg | Aktueller Build |
| [B · Mehrere Verbindungen](#b-mehrere-verbindungen) | Zwei Server desselben Typs funktionieren unabhängig | A1–A2 |
| [C · Medienserver](#c-medienserver) | Jellyfin, Emby und Plex erfüllen dieselben Kernaufgaben | B, Geräteabnahme wie in A3 |
| [D · Gemeinsame Mediathek](#d-gemeinsame-mediathek) | Gemeinsame Suche, Favoriten, Fassungen und Weiterschauen | B, erster Vergleich mit C |
| [E · Dateien und NAS](#e-dateien-und-nas) | Eine vollständige Mediathek ohne Medienserver | B, D für die Zusammenführung |
| [F · Synchronisation und Dienste](#f-synchronisation-und-dienste) | Geräteeinrichtung, Verlauf, Untertitel und Metadaten | B für Einstellungen, D–E für Titel |
| [G · Cloud und Offlinebetrieb](#g-cloud-und-offlinebetrieb) | Dateien aus der Cloud und Downloads für unterwegs | E, F für die Gerätekopplung |
| [H · Weitere Integrationen](#h-weitere-integrationen) | Weitere Protokolle, Geräte und externe Apps | Je nach Funktion B, D oder E |
| [I · Freigabe](#i-freigabe) | Reproduzierbarer Build, Feldtest, TestFlight und App Store | A und alle im jeweiligen Build enthaltenen Funktionen |

**Arbeitsweise.** Von oben nach unten abarbeiten. Bei einem fehlenden Gerät oder Anbieterzugang den offenen Test mit Grund vermerken und das nächste unabhängige Paket vorziehen. Ein Häkchen braucht einen Nachweis direkt am Punkt, etwa eine Revision mit Testname oder einen anonymisierten Gerätebericht. Die erste Store-Version kann nach D den Ablauf I durchlaufen. Für spätere Ausbaustufen I wiederholen. Die vollständige Integrationsabnahme umfasst auch E–H.

## A Ausgangslage

Lokaler Stand am 14. Dezember 2026 · Build 29. [Kater](README.md) verbindet je ein Jellyfin-Konto, eine M3U-Liste und einen Xtream-Zugang mit XMLTV. AVPlayer und MPV sind eingebunden. Für den Konfigurationsimport gibt es [lokale Tests](Tests/MediaCoreTests/ConfigurationTests.swift). Der Transport über iCloud und die Abnahme auf einem echten Apple TV sind offen.

- [x] **A1** Lokalen Ausgangsstand prüfen. Am 14. Dezember 2026 bestanden auf dem Mac mit Build 27 (Arbeitsstand auf Basis von `dc17aca`) 79 Tests in `scripts/test.sh`. Von acht übersprungenen Tests bestand anschließend `pacedTransportBytes` mit beiden HD-Testdateien (`regular` und `unmarked`). Sieben Tests mit `PLAYER_FIXTURES=1` bleiben für den [Prüfablauf](#prüfablauf) mit lokalen Testservern offen.
- [ ] **A2** Mit dem bisherigen Speicherformat einen synthetischen Testbestand erzeugen. Ein Jellyfin-Konto mit ausstehendem Stopp bei 18:42, Sprachwahl und gewählter Fassung, je ein M3U- und Xtream-Zugang mit Favoriten sowie ein zweiter Fall mit temporärer Verbindung. Im Test einen eigenen Schlüsselbunddienst verwenden. Vor jedem Umbau das erfolgreiche Wiederherstellen belegen.
- [ ] **A3** Die [Alpha-Kriterien](ALPHA.md#5-decide-when-to-call-it-alpha) mit dem aktuellen Build nachholen. MP4, mehrsprachiges MKV, HLS und kontinuierliches MPEG-TS prüfen. Gerätewechsel, Ton, Untertitel, Fernbedienung und Ausfälle im [Feldtest](docs/FIELD-TEST.md) festhalten.
- [ ] **A4** Vor der ersten Weitergabe die tatsächlich eingebundenen Bibliotheken prüfen. [MPVUI 0.11.0](Package.swift) bindet laut [Paketbeschreibung](https://github.com/LePips/MPVUI/blob/0.11.0/Package.swift) `Libmpv-GPL` ein. Lizenz, Weitergabe, Quellcode, Signierung und Store-Bedingungen zusammen bewerten. Bleibt die Freigabe offen, eine geeignete Alternative oder einen Build ohne eingebundene MPV-Bibliothek testen und die verlorenen Formate ausweisen. Ein Schalter in den Einstellungen ändert die gelinkten Bibliotheken nicht. Für den eigenen Code gilt die [MPL 2.0](NOTICE.md). Die [Lizenzanalyse](docs/PLAYER-LICENSES.md) behandelt die Player-Komponenten. Neben der [AVPlayer-Variante](docs/TESTFLIGHT.md) bestanden die drei unsignierten Archive des [Hybrid-Builds](docs/LGPL-BUILD.md) die lokale Prüfung. Offen bleiben die Nachweise zur Weitergabe und die Prüfung auf signierten Geräten.
- [ ] **A5** Den geprüften Alpha-Build mit Anleitung und bekannten Grenzen an eine zweite Testperson geben. Installation, erste Verbindung und Fehlerbericht ohne Hilfe durchspielen.

**Abnahme.** Der alte Datenbestand lässt sich reproduzieren. Für Geräte, Player und Weitergabe ist dokumentiert, was tatsächlich geprüft wurde. B beginnt nach A2, auch wenn A3–A5 noch laufen.

## B Mehrere Verbindungen

Heute bestimmt der Typ `Source` den Speicherplatz. Die vorhandene `Account.id` ist der Ausgangspunkt für die lokale Verbindungs-ID. Eine Verbindung bezeichnet einen konkreten Zugang zu einem Server, einer Freigabe oder einer Liste. Ein Profil bestimmt, wessen Bibliothek und Verlauf sichtbar sind.

- [ ] **B1** In [Media.swift](Sources/MediaCore/Media.swift) Quellentyp, Verbindung, Profil und Medien-ID trennen. Zwei Testserver liefern beide die Folge `42` mit verschiedenen Postern und Positionen. Dasselbe für zwei gleich benannte Sender mit gleicher XMLTV-ID prüfen. Für den Verlauf die Medien-ID immer mit Verbindung und Profil kombinieren.
- [ ] **B2** [Vault](Sources/MediaCore/Vault.swift) auf mehrere Einträge je Typ umstellen. Den Bestand aus A2 mit seiner UUID und seinen Schlüsseln übernehmen. Neue Einträge schreiben, wieder einlesen und vergleichen, dann die Migration abschließen. Unterbrechungen vor und nach jedem Schritt, zweiten Start und Rückkehr zum letzten lesbaren Stand testen. Ein abgemeldetes Konto darf bei erneutem Start nicht zurückkehren.
- [ ] **B3** [Konfigurationsimport](Sources/MediaCore/ConfigurationSnapshot.swift) versionieren. Alte Daten lesen, mehrere Verbindungen gleichen Typs importieren und lokale IDs auf dem Zielgerät zuordnen. Mehrdeutige Zuordnungen bestätigen lassen. Temporäre Verbindungen, Sitzungstoken und geschützte IPTV-URLs bleiben außen vor.
- [ ] **B4** In [Library](Sources/MediaPlayer/Library.swift) Konten, Kataloge, Bilder, Ladezustand, Fehler, laufende Anfragen und [offene Positionsmeldungen](Sources/MediaCore/ProgressJournal.swift) pro Verbindung und Profil verwalten. Nach Abmeldung verspätete Antworten verwerfen. Erneute Anmeldung desselben Nutzers behält dessen offene Positionen.
- [ ] **B5** Unter [Quellen](Sources/MediaPlayer/SourcesView.swift) Hinzufügen, Benennen, Bearbeiten, Erneut anmelden und Entfernen getrennt anbieten. Beim Entfernen auf ungesendete Positionen hinweisen. Nur die betroffenen Schlüssel, Daten, Bilder und Favoriten löschen. Die erste Einrichtung mit nur einer Quelle kurz halten.
- [ ] **B6** Suche, Startseite, Wiedergabe, Senderliste und Guide mit zwei Jellyfin- und zwei IPTV-Verbindungen testen. A spielt, B lädt langsam. Danach A entfernen, Kater neu starten und den Bestand von B mit den Testdaten vergleichen. Beim Senderwechsel die bisherige Verbindung zuerst schließen.

**Abnahme.** Folge `42` steht auf A bei 18:42 und auf B bei 06:10. Nach Neustart, Profilwechsel, Verbindungsabbruch und erneuter Anmeldung stimmen Zeit, Poster und Tonspur. Ein Stopp auf A erzeugt genau eine wirksame Änderung bei A und keine bei B. Die beiden gleich benannten Sender behalten ihre eigenen Programme und Sterne.

## C Medienserver

- [ ] **C1** Aus der bestehenden Jellyfin-Implementierung kleine gemeinsame Schnittstellen für Anmeldung, Katalog, Wiedergabe und Fortschritt ableiten. Die Kopplung von `Shelf` an `Jellyfin.Collection` und von `ProgressServer` an `Jellyfin.Event` lösen. Live-TV und Dateiquellen müssen keine Serverfunktionen vortäuschen. Zuerst Jellyfin durch dieselben Tests schicken.
- [ ] **C2** [Emby](https://dev.emby.media/doc/restapi/index.html) zuerst über eine manuelle Serveradresse anbinden. Von der Anmeldung bis zum bestätigten Stopp eine Folge durchspielen. Danach [Emby Connect](https://dev.emby.media/doc/restapi/Emby-Connect.html), Serverauswahl und TV-Anmeldung ergänzen. Eigene Testantworten für Emby verwenden.
- [ ] **C3** [Plex Media Server](https://developer.plex.tv/pms/) mit Kontoanmeldung, Code am Fernseher, Serverauswahl, freigegebenen Bibliotheken und Profilwechsel anbinden. Lokalen und entfernten Zugriff getrennt testen. Bei fehlender Berechtigung die betroffene Verbindung und den nächsten Schritt anzeigen.
- [ ] **C4** Für jeden Server den Funktionsumfang aus der Tabelle prüfen. Abweichungen je Dienst und Serverversion dokumentieren. Unverfügbare Aktionen ausblenden oder begründen. API-Bedingungen und benötigte Freigaben vor der Verteilung anhand der offiziellen Dokumentation prüfen.

| Prüffall je Server | Erwartetes Ergebnis |
| --- | --- |
| Anmelden, neu starten, Profil wechseln, Sitzung widerrufen | Nur freigegebene Bibliotheken und der passende Verlauf erscheinen. Andere Quellen bleiben erreichbar. |
| Film, Serie, Staffel, Special, Sammlung, Playlist | Reihenfolge, Poster, Beschreibung und Suche stimmen mit dem Server überein. Große Listen laden seitenweise. |
| Zwei Fassungen, mehrere Tonspuren und Untertitel | Fassung auswählen, Sprache und Rolle trotz geänderter Spurnummern behalten. Original bevorzugen und die Transkodierungseinstellung einhalten. |
| Start, Pause, Rücksprung, Stopp, Netzverlust | Die bestätigte Position stimmt auf dem zweiten Gerät. Konflikte sind explizit lösbar. „Gesehen“, Favoriten und Bewertungen landen beim richtigen Profil. |
| Lokal, unterwegs, Server offline | Direktzugriff und gespeicherter Katalog funktionieren gemäß Verfügbarkeit. Bei Ausfall bleiben die anderen Quellen nutzbar. |

**Abnahme.** Für Jellyfin, Emby und Plex liegen je ein reproduzierbarer Test mit simulierten Antworten und ein Durchlauf mit einem autorisierten Server vor. Die Position lässt sich in beide Richtungen zwischen iPhone und Apple TV übernehmen.

## D Gemeinsame Mediathek

- [ ] **D1** Pro Verbindung direkten Zugriff und lokale Indizierung unterstützen. Gültige Daten sofort anzeigen, Änderungen im Hintergrund übernehmen. Nach Rechteentzug betroffene Inhalte sofort ausblenden. Nur nach einem vollständigen Abgleich oder bestätigter Löschung Einträge aus dem Index entfernen. Abbruch und leere Antwort unterscheiden.
- [ ] **D2** Titel, Fassung und abspielbare Datei getrennt modellieren. Nur mit belastbarer gemeinsamer Kennung, passendem Medientyp und bei Serien eindeutiger Folge zusammenführen. Gleicher Titel, gleiches Jahr oder gleiche Laufzeit reichen allein nicht. Manuelles Trennen und erneutes Zuordnen ermöglichen.
- [ ] **D3** Eine Suche, eine Merkliste und eine Zeile „Weiterschauen“ über alle freigegebenen Verbindungen anbieten. Nach Quelle filtern. Auf der Detailseite Quelle, Schnittfassung, Auflösung, Sprache und Verfügbarkeit vor dem Start zeigen. Doppelte Sender bleiben separat wählbar.
- [ ] **D4** Zuletzt bestätigte Fassung bevorzugen. Ist sie offline, verfügbare Alternativen anzeigen. Bei unklarer Zeitachse zwischen „Von vorne“ und „Position übernehmen“ wählen lassen. Fortschritt und Bewertungen nur an die tatsächlich gewählte Verbindung und das aktive Profil senden.
- [ ] **D5** Suche, Startseite, nächste Folge und manuelle Korrekturen bei wechselnder Reihenfolge der Serverantworten prüfen. Mit großem Katalog Ladezeit, Speicherbedarf und Zeit bis zum ersten bedienbaren Treffer gegen A vergleichen.

**Abnahme.** Ein Film auf drei Servern hat eine Detailseite mit drei Quellen. Die Kinofassung und der Director’s Cut bleiben unterscheidbar. Ein gleichnamiges Remake bleibt ein eigener Treffer. Beim Ausfall eines Servers kann ich eine andere Quelle wählen, ohne dessen Verlauf zu überschreiben.

## E Dateien und NAS

- [ ] **E1** Auf Mac, iPhone und iPad Dateien, Ordner, externe Laufwerke und [iCloud Drive](https://support.firecore.com/hc/en-us/articles/33226933888151-Streaming-from-iCloud-Drive) über die Systemauswahl öffnen. Zugriff nach Neustart, entzogenes Recht und getrenntes Laufwerk behandeln. Auf Apple TV separat prüfen, welche ausgewählten Dateien sich über ein anderes Gerät bereitstellen lassen.
- [ ] **E2** Eine gemeinsame Dateischnittstelle für Ordner, Dateiinformationen, Lesen ab Byteposition, Abbruch und Wiederaufnahme schaffen. Mit lokalen Dateien und HTTP/HTTPS beginnen. Vor- und Rücksprung mit und ohne Teilanfragen testen. Große Dateien beim Streamen nicht komplett in den Speicher laden.
- [ ] **E3** Scanner und lokalen Index bauen. Filme, Serien, Staffeln, Specials, externe Untertitel, lokale Poster und NFO-Dateien erkennen. Umbenennen, Verschieben, Löschen, unterbrochene Scans und Wiederaufbau des Index testen. Korrekturen, Favoriten und Fortschritt überstehen einen Neuaufbau.
- [ ] **E4** [TMDB](https://developer.themoviedb.org/docs) für die optionale Erkennung ergänzen. Vorhandene Serverdaten und manuelle Zuordnungen respektieren. Sprache, alternative Treffer, Ausschluss privater Ordner und Betrieb ohne Netz anbieten. Nur erforderliche Suchdaten übertragen.
- [ ] **E5** SMB 2/3 für NAS, Mac und PC anbinden. Freigabe finden oder manuell eingeben, mit Gast- und Benutzerzugang lesen und nach Ruhezustand wiederverbinden.
- [ ] **E6** WebDAV über HTTPS mit einer Nextcloud-Testinstanz prüfen. Sonderzeichen, große Ordner, abgelaufenen Zugang und unterbrochene Übertragungen abdecken.
- [ ] **E7** NFS ergänzen. Nur lesenden Zugriff, fehlende Rechte und eine verschwundene Freigabe prüfen. Für SMB, WebDAV und NFS denselben Testordner und dieselben Such- und Wiedergabetests verwenden.

**Abnahme.** Eine frische Installation mit nur einer NAS-Freigabe zeigt nach dem Scan Poster, Staffeln und Untertitel. Eine neue Folge erscheint nach einem erneuten Scan. Bei getrenntem NAS bleibt der Katalog erhalten. Nach Wiederverbindung geht es an derselben Stelle weiter.

## F Synchronisation und Dienste

| Daten | Maßgeblicher Stand | Verhalten bei Konflikten |
| --- | --- | --- |
| Servermedien | Server und aktives Profil | Offene lokale Änderungen behalten, beide Positionen anbieten. Auch ein Rücksprung ist gültig. |
| Dateien und Freigaben | Lokaler Verlauf je Profil und Fassung | Optional über iCloud abgleichen. Unterschiedliche Schnitte getrennt halten. |
| Quellen, Favoriten, Anzeigeoptionen | Bewusste Auswahl des Nutzers | Ersten Import und spätere Änderungen unterscheiden. Entfernte Einträge dürfen nicht wieder erscheinen. |
| Zugangsdaten und Geräteoptionen | Schlüsselbund bzw. lokales Gerät | Auf neuen Geräten erneut authentifizieren oder einen separat geprüften geschützten Transfer anbieten. |

- [ ] **F1** iCloud-Sync ausdrücklich aktivierbar machen. Zuerst Quellenzuordnung, Favoriten und Einstellungen aus B3 auf ein frisches Gerät übernehmen. Danach Änderungen, Löschungen, doppelte Zustellung, Offlinephasen, Abmeldung und iCloud-Kontowechsel auf zwei Geräten prüfen.
- [ ] **F2** Lokale Merkliste, Sammlungen, Zuordnungen und Wiedergabestände für Dateien abgleichen. Einen Film von derselben Freigabe auf zwei Geräten mit unterschiedlichen lokalen Verbindungs-IDs erkennen. Nicht verfügbare Pfade wieder zuordnen lassen.
- [ ] **F3** [Trakt](https://support.firecore.com/hc/en-us/articles/4405098078743-Trakt-Sync) optional verbinden. Verlauf, Fortschritt und Bewertungen je Profil übertragen. Doppelte Meldungen beim Wiederholen vermeiden. Bei Servermedien bleibt der jeweilige Server maßgeblich. Verknüpfung trennen und ausstehende Übertragungen stoppen können.
- [ ] **F4** OpenSubtitles mit Sprachauswahl, Treffern pro Fassung, Vorschau, Zeitversatz und Löschen ergänzen. Eingebettete und lokale Untertitel bleiben ohne Dienst verfügbar.
- [ ] **F5** IntroDB.app und TheIntroDB.org nur bei fehlenden passenden Servermarken abfragen. Unplausible Zeitbereiche verwerfen. Intro und Abspann separat einstellbar machen.
- [ ] **F6** Zusätzliche Bewertungen wie IMDb und Rotten Tomatoes nur aus zulässigen Datenquellen anzeigen. Herkunft und Skala nennen. Bei fehlendem Zugriff die vorhandene Bibliotheksbewertung behalten.

**Abnahme.** Ohne Zusatzkonto funktionieren Bibliothek und Wiedergabe. Bei aktivierter Synchronisation erscheint ein neuer Favorit auf dem zweiten Gerät und bleibt nach dem Löschen auch nach einer Offlinephase entfernt. Ein Ausfall aller Zusatzdienste verhindert keinen Filmstart.

## G Cloud und Offlinebetrieb

- [ ] **G1** Eine Cloud-Verbindung über die Dateischnittstelle aus E2 abbilden. Anmeldung im Systembrowser, minimale Zugriffsrechte, Ordnerfreigabe, Token-Erneuerung und Widerruf prüfen. Auf Apple TV den Zugang über ein zweites Gerät einrichten und den gewählten Ordner öffnen.
- [ ] **G2** Google Drive als ersten Anbieter vollständig umsetzen. Danach OneDrive und Dropbox einzeln anbinden. Je Anbieter einen großen Ordner blättern, eine Datei suchen, abspielen, weit vorspulen und nach Ablauf des Zugangs erneut anmelden.
- [ ] **G3** Erlaubte Downloads auf iPhone, iPad und Mac mit Speicherprüfung, Fortschritt, Pause, Fortsetzung, Abbruch, Integritätsprüfung und Löschen umsetzen. Ton- und Untertitelwahl mitnehmen. Download und temporären Stream-Puffer getrennt behandeln.
- [ ] **G4** Im Flugmodus eine Folge bis 18:42 abspielen. App schließen, offline fortsetzen und später mit dem richtigen Konto abgleichen. Speicherknappheit, entfernte Quelle und Profilwechsel testen.
- [ ] **G5** Weitere Cloud-Anbieter einzeln nach demselben Verfahren prüfen. Zuerst Box, pCloud und MEGA, danach Yandex Disk, Aliyun Drive, Baidu NetDisk, 115 Drive, 123 Drive und GuangYaPan. Pro Dienst API-Zugang, Nutzungsbedingungen, Plattformen und Testergebnis festhalten. Fehlender Zugang bleibt als offene Lücke sichtbar.

**Abnahme.** Jeder als unterstützt ausgewiesene Dienst besteht G2. Ein unterbrochener Download lässt sich fortsetzen oder sauber entfernen. Bei einem Konflikt nach der Rückkehr ins Netz bleibt die Auswahl zwischen beiden Positionen erhalten.

## H Weitere Integrationen

- [ ] **H1** SFTP, UPnP/DLNA und anschließend FTPS, FTPES und FTP ergänzen. Je Protokoll dokumentieren, ob sich Ordner durchsuchen, indizieren, abspielen und herunterladen lassen. Unsichere Verbindungen klar kennzeichnen. Den Testordner aus E wiederverwenden.
- [ ] **H2** STRM für direkte Medienlinks und [STRMLNK](https://support.firecore.com/hc/en-us/articles/31568155261207-STRMLNK-Files) für die Übergabe an externe Apps unterscheiden. Ziel anzeigen, erlaubte Linktypen prüfen, Schleifen und defekte Links abfangen. Beim Öffnen in einer anderen App keinen Wiedergabestand erfinden.
- [ ] **H3** Vorhandenes AirPlay und Bild-in-Bild je Player, Untertitelart und Quelle prüfen. Google Cast ergänzen. Verbindung trennen und lokal fortsetzen. Auf Apple TV über Top Shelf direkt zur passenden Folge gelangen. Gesperrte Profile dürfen dort keine privaten Titel verraten.
- [ ] **H4** AirDrop-Import und zeitlich begrenzte WLAN-Übertragung mit bewusster Freigabe und Abbruch anbieten. Unvollständige Dateien und doppelte Namen testen.
- [ ] **H5** Aufrufe über App-Links zum Öffnen, Abspielen, Merken und Herunterladen definieren. Für externe Apps eine dokumentierte [Schnittstelle nach dem Vorbild von Infuse](https://support.firecore.com/hc/en-us/articles/215090997-API-for-Third-Party-Apps-Services) anbieten. Lokalen „Now Playing“-Zugriff nur nach Aktivierung, lesend und widerrufbar umsetzen. Ohne Freigabe bleiben Verlauf und Wiedergabe privat.
- [ ] **H6** Die [CarPlay-Prüfungen](ALPHA.md#4-carplay-in-parallel) für alle geeigneten Quellen wiederholen. Menü, Audio, Unterbrechungen und Wechsel der Videoverfügbarkeit testen. Simulator, Berechtigungen und tatsächliche Fahrzeugtests getrennt ausweisen.

**Abnahme.** Aus einer anderen App lässt sich ein freigegebener Titel gezielt öffnen. Die Rückkehr zur lokalen Wiedergabe erhält die Position. Abgelehnte Freigaben, unbekannte Empfänger und nicht verfügbare Ausgabegeräte beeinträchtigen den normalen Player nicht.

## I Freigabe

- [ ] **I1** Umfang des Kandidaten festlegen. Pro Dienst und Plattform Anmeldung, Suche, Wiedergabe, Fortschritt, Offlinebetrieb und bekannte Einschränkungen dokumentieren. Mit der [Funktionsliste](https://firecore.com/infuse) und den [Versionshinweisen](https://firecore.com/releases) abgleichen. Offene Dienste bleiben mit eigener Aufgabe aufgeführt.
- [ ] **I2** Den [Prüfablauf](#prüfablauf) mit einer Neuinstallation und einem Update vom letzten verteilten Build ausführen. Für den vollständigen Ausbau das Szenario am Dokumentanfang mit allen acht Verbindungen wiederholen. Zusätzlich je eine Filmquelle und eine IPTV-Quelle einzeln testen.
- [ ] **I3** Lizenznachweise der Player-Komponenten aus A4, Drittanbieterhinweise, API-Rechte, Datenschutzangaben, Zugangsdaten, Berechtigungen und tatsächliche Netzwerkzugriffe des Release-Builds kontrollieren. Keine realen Quelladressen, Konten, privaten Medien oder Schlüssel im Repository, in Berichten oder in den Store-Bildern.
- [ ] **I4** Aus einem frischen Checkout alle drei Targets bauen und signieren. Open-Source-Lizenz, reproduzierbare Anleitung, bekannte Grenzen und einen getesteten Wiederherstellungsweg für App **und** gespeicherte Daten bereitstellen. Revision und Build eindeutig festhalten.
- [ ] **I5** Kandidaten über TestFlight mit einer zweiten Person prüfen. Fehler mit bereinigtem Bericht reproduzieren, beheben und betroffene Prüfungen wiederholen. Für App Review eine funktionierende, autorisierte Testbibliothek und verständliche Anmeldeschritte bereitstellen.
- [ ] **I6** Nach Freigabe zur Veröffentlichung die geprüften Plattformen einreichen. Rückfragen und Korrekturen dokumentieren. Nach Veröffentlichung Installation aus dem Store, Update, Anmeldung und erste Wiedergabe prüfen. Den getesteten Stand mit Versionshinweisen markieren.

**Abnahme.** Eine Person ohne Xcode kann Kater aus dem Store installieren, eine eigene Quelle verbinden, auf einem zweiten Gerät weiterschauen und eine Störung melden. Für jede noch fehlende Integration ist ersichtlich, was zur Freigabe fehlt.

## Prüfablauf

**1. Bei jeder Änderung** die betroffenen Tests erweitern und die lokale Testsuite aus dem Projektverzeichnis ausführen. Bei Bedarf das vollständige Xcode über `DEVELOPER_DIR` auswählen.

```sh
scripts/test.sh
```

**2. Bei Änderungen an Quellen oder Wiedergabe** zuerst die [lokalen Testserver einrichten](docs/PLAYBACK.md#repeat-the-mac-experiment). Für die HD-Prüfungen vor dem Start des lokalen IPTV-Anbieters zusätzlich `scripts/hd-fixtures.sh` ausführen. Die folgenden Befehle nacheinander mit freien Testservern ausführen. Sie verändern den Zustand des Testkontos.

```sh
PLAYER_FIXTURES=1 scripts/test.sh
PLAYER_HD_FIXTURES=1 scripts/test.sh --filter pacedTransportBytes
scripts/check-tracks.sh
scripts/check-recovery.sh
scripts/check-starts.sh
python3 scripts/check-simulator.py phone --playback origin --settle 145
python3 scripts/check-simulator.py tv --playback resume
```

Den [Gerätewechsel](docs/SIMULATORS.md#reproduce-the-handoff) in Gegenrichtung und auf dem iPad wiederholen. Bei Änderungen am Guide zusätzlich `scripts/check-scale.sh` und `python3 scripts/check-guide.py` ausführen. Diese Prüfungen decken den bisherigen Jellyfin- und IPTV-Pfad ab. Für jeden neuen Anbieter gleichwertige eigene Testfälle ergänzen.

**3. Vor jeder Freigabe** die [Geräteprüfung](docs/FIELD-TEST.md) auf dem tatsächlichen Kandidaten durchführen. Einzelwerte und schlechtesten Versuch neben dem Median aufbewahren.

| Prüfung | Bestehendes Alpha-Ziel für den Kandidaten |
| --- | --- |
| Erstes sichtbares Bild im stabilen LAN | Median aus fünf warmen Starts je Gerät höchstens 3 s bei Direktwiedergabe und 5 s beim Senderwechsel. Kaltstart separat messen. |
| Gerätewechsel | Nach bestätigter Pause bei 18:42 in beiden Richtungen höchstens 2 s Abweichung. Sprache und Untertitel separat prüfen. |
| Live-TV | Zehn Wechsel ohne überlappende Streams, dann 30 Minuten ohne Absturz oder wachsenden Tonversatz. Bei fehlendem Guide bleibt der Sender abspielbar. |
| Bedienung | iPhone, Mac und Apple TV auf Hardware, iPad in zwei Fenstergrößen. Fernbedienung, Tastatur, Touch, VoiceOver und große Schrift prüfen. |
| Fehler und Datenschutz | Keine verlorene Position, kein Schreibzugriff auf das falsche Profil, keine offengelegten Zugangsdaten. Ein ausgefallener Anbieter blockiert keinen anderen. |

**Nachweis je Aufgabe** · Kennung, Build und Revision, Gerät und Betriebssystem, Test oder Handlung, erwartetes und beobachtetes Ergebnis, offene Abweichung. Reale Zugangsdaten und Rohprotokolle bleiben außerhalb des Projekts.
