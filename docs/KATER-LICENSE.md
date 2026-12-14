# Warum Kater die MPL 2.0 verwendet

Wer Kater verwendet, soll auch nachvollziehen können, was beim Abspielen passiert. Warum wechselt der Player die Tonspur? Was meldet er an Jellyfin zurück? Kann ich das auf meinem Gerät ändern? Dieses Versprechen aus dem [Manifest](../MANIFESTO.md) gilt für jede Fassung, die wir weitergeben.

Für den eigenen Quellcode von Kater haben wir die **Mozilla Public License 2.0** gewählt. Der [Lizenztext](../LICENSE) bleibt unverändert. [NOTICE.md](../NOTICE.md) beschreibt, welche Dateien erfasst sind und wo für andere Bestandteile eigene Bedingungen gelten.

## Was das beim Weiterentwickeln bedeutet

Ein Beispiel ist die [Auswahl der Tonspur](../Sources/MediaCore/TrackPreference.swift). Wer dort die Erkennung von Audiodeskription verbessert, kann die Änderung privat nutzen. Wer die geänderte App an andere weitergibt, muss den Empfängern auch den erfassten Quellcode einschließlich der Änderungen unter der MPL 2.0 zugänglich machen und ihnen mitteilen, wie sie ihn erhalten. Ein Beitrag an unser Projekt bleibt freiwillig.

Eine neue, eigenständige Datei ohne übernommenen MPL-Code kann eine eigene Lizenz haben. Die MPL erlaubt auch kommerzielle Nutzung. Dass wir Kater selbst kostenlos und ohne Werbung anbieten wollen, ist unsere Produktentscheidung. Die Rechte am Namen und am [Logo](BRANDING.md) sind davon getrennt.

Die Details stehen in [MPL 2.0, insbesondere §§ 1.10, 2.3 und 3.1–3.3](https://www.mozilla.org/en-US/MPL/2.0/). Mozilla erläutert die Pflichten bei der Weitergabe in den [FAQ](https://www.mozilla.org/en-US/MPL/2.0/FAQ/).

## Vor der ersten Weitergabe

1. Rechte an den Beiträgen, übernommenen Dateien und Bildern prüfen. Bestehende Urheber- und Lizenzvermerke erhalten.
2. Die ausgelieferte Revision kennzeichnen und die zugehörigen Quellen samt Lizenztext, Hinweisen und Bauanleitung aus einem sauberen Checkout prüfen. Den Empfängern direkt beim Build den funktionierenden Bezugsweg nennen.
3. Je Plattform die tatsächlich eingebundenen Komponenten dokumentieren. Für den [Hybrid-Build](LGPL-BUILD.md) sind unter anderem die passenden Quellen der Hilfsbibliotheken, der Austausch der Bibliothek und die Signierung noch zu prüfen. Die [Analyse zu mpv und FFmpeg](PLAYER-LICENSES.md) behandelt die Bedingungen für diese Komponenten und den gewählten Vertriebsweg gesondert.

Die MPL für Kater allein klärt die Weitergabe eines konkreten TestFlight- oder App-Store-Builds nicht. Diese Übersicht ersetzt keine rechtliche Prüfung.
