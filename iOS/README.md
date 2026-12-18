# QUWA 0.1 für iPhone

Eigenständiges SwiftUI-Target im Fork hak7ov/QUWA, Stand 7be90e0.
Grundlage für die FD4B-Erkennung sind docs/PROTOCOL.md und DeviceFamily.swift im Fork.
Die Zuordnung geht laut ATTRIBUTION.md auf b-nnett/goose zurück.
Kein NOOP-Code eingebunden. Im Fork fehlt eine allgemeine Lizenz. Auch private
Nutzung erteilt keine pauschalen Bearbeitungsrechte an fremdem Code.
Vor Übernahme oder Weitergabe fremder Teile Rechte klären.

## Start

1. ZIP entpacken und iOS/QUWA.xcodeproj in Xcode 15 oder neuer öffnen.
   Im Git-Arbeitsbaum wird das Projekt ignoriert. Bei Bedarf im Ordner iOS mit
   `xcodegen generate` aus project.yml erzeugen (nicht im macOS-Projekt).
2. Im Target QUWA unter Signing & Capabilities das eigene Team wählen und
   gegebenenfalls die Bundle-ID ändern. Ein echtes iPhone ab iOS 17 auswählen.
3. Run drücken, Bluetooth erlauben, Diagnose einschalten, WHOOP suchen und antippen.
   Falls nötig das Band in den Kopplungsmodus versetzen und konkurrierende Verbindungen beenden.

## Gerätebefund und nächste Messung

Für WG50_r52 / 50.44.1.0 hat der Nutzer Live-Puls 2A37 und FD4B0001 mit
Schreibkanal 0002 und Notify 0003/04/05/07 bestätigt. Alle neuen Funktionen
sind auf dieser Firmware unbestätigt. Nur Vordergrund, kein Cloud-Upload.
Die Tests unter Linux ersetzen keinen iOS-Build.

1. Diagnose einschalten und verbinden. 2A37 bleibt unabhängig. 180F/2A19 und
   2BED werden, falls verfügbar, gelesen bzw. abonniert. Vier FD4B-Kanäle
   sollten aktiv werden. W0 allein reicht nicht für bestätigte Schreibvorgänge.
2. Hello manuell senden. Nur Antworten 36/38 mit passender Befehlsnummer,
   Ursprungssequenz und Ergebnis 1 geben die Folgeabfragen frei. Bei Timeout
   Diagnose prüfen. Status 2 bedeutet ausstehend. Kein automatischer Fallback.
3. Akku mit dem Standardwert vergleichen. Speicherbereich abfragen und dann
   einmal je Verbindung Verlauf anfordern. Die Bandzeit, Seiten, Pulsmarker
   und K10/R17-Rohwerte sind experimentell. Keine EKG-Interpretation.
   Ohne Blockbestätigung kann die Übertragung nach einem Block stehen bleiben.
   Bei Bedarf trennen. Bis 1500 unterschiedliche Verlaufsdatensätze im RAM,
   keine dauerhafte Synchronisierung. Die Diagnose zeigt die letzten 60
   Ereignisse mit bis zu 32 Byte je Fragment. Keine sensiblen Logs veröffentlichen.
4. Schlaffenster manuell festlegen. Angezeigt wird der Median verfügbarer
   Puls-Kandidaten im Zeitfenster, kein Schlafnachweis. RMSSD verwendet nur
   2A37-Intervalle (300–2000 ms) und ist kein WHOOP-Score.
   MG bleibt ein reserviertes lokales Analyseprofil ohne eigene Befehle.

## Protokoll und Grenzen

- NOOP docs/PROTOCOL.md §2.2 und DeviceFamily.swift liefern das Hello (145).
  Die übrigen Anfragen nutzen Typ 35, fortlaufende Sequenz und Null-Padding.
  GET_BATTERY_LEVEL (26) und die Deutung der ersten beiden Antwortbytes als
  Zehntelprozent stammen aus NOOP PostHooks.swift und sind für V5 unbestätigt.
- [Goose ba9ae02](https://github.com/b-nnett/goose/tree/ba9ae02) ist die
  in ATTRIBUTION.md genannte 5.0-Referenz. GooseBLEClient.swift und
  GooseBLEClient+Parsing.swift dokumentieren Bereich (34), Verlauf (22),
  Seiten und Batterie. Rust/core/src/protocol.rs und export.rs beschreiben
  Paketstruktur und mögliche Pulsmarker. Header-CRC16 und Nutzdaten-CRC32
  werden pro Kanal geprüft. Keine Befehle zum Bestätigen, Löschen, Setzen
  der Uhr, Aktivieren von Rohdatenmodi oder Ändern der Firmware.

## Tests mit synthetischen Daten

    swiftc App/Measurement.swift App/Puffin.swift Tests/main.swift -o /tmp/quwa-tests && /tmp/quwa-tests

## RR und RMSSD prüfen

Nur das RR-Feld von 2A37 liefert Daten (Ticks × 1000/1024 ms).
Das Fenster umfasst bis zu 60 gültige Intervalle der letzten 120 Sekunden.
Leere oder fehlerhafte Pakete, verworfene RR und Pausen über fünf Sekunden
unterbrechen die Paarbildung. Zwischen den Segmenten wird keine Differenz
gebildet. RMSSD ist die Wurzel aus der Summe der quadrierten Differenzen
geteilt durch die Zahl der zulässigen Paare. Mindestens 30 Intervalle,
15 Paare und ein neues Paar sind für eine Aktualisierung erforderlich.
Die Grenzen sind technische Annahmen, keine klinisch validierten Kriterien.

Gerätetest mit Diagnose: Nach der ersten Anzeige bei ausbleibenden RR
prüfen, dass der Empfangszeitstempel der letzten Berechnung trotz laufendem
Puls gleich bleibt. Nach 30 Sekunden erscheint „Veraltet“. Auch wenn das
Fenster leerläuft, bleibt der letzte Wert bis zur Trennung erhalten.
Nach Wiederaufnahme dürfen Lücken keine künstlichen HRV-Spitzen erzeugen.
