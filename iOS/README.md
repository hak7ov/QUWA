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

## Grenzen und Gerätetest

Unter Linux nur Swift-Syntax und Projektstruktur geprüft. Kein Xcode-Build,
kein Hardwaretest, kein Nachweis des Betriebs ohne Abo. Auf dem iPhone prüfen:

- Geräteauswahl anhand des Namens oder FD4B. Der Name allein belegt das Modell
  nicht. FD4B wird als gemeinsame Familie angezeigt. Modell 2A24 und Firmware 2A26
  separat mit den tatsächlichen Geräteangaben vergleichen. Fehlende Werte bleiben offen.
- Das Band muss Bluetooth Heart Rate Broadcast (180D/2A37) anbieten. QUWA aktiviert
  diesen Gerätetransmitter nicht. Falls nötig zuvor in der WHOOP-App aktivieren,
  sofern verfügbar. Ohne diesen Dienst gibt es in 0.1 keinen Live-Puls.
  Mit Referenzanzeige vergleichen. Nach 10 Sekunden ohne Messung verschwindet der Wert.
- Bluetooth abschalten, Verbindung abbrechen und manuell neu verbinden.
  Berechtigungsverweigerung, fehlende Dienste und Kontaktverlust prüfen.
- Diagnose zeigt von iOS gemeldete Dienste und Eigenschaften sowie Hex-Vorschauen
  der abgerufenen Standardwerte. Keine automatische Speicherung, kein Upload.
  Unbekannte Merkmale werden weder ausgelesen noch abonniert. Keine proprietären
  Schreibbefehle, keine Uhr-, Firmware- oder Verlaufsänderung. CoreBluetooth
  aktiviert nur die Standard-Pulsbenachrichtigung.
- Nur Vordergrundbetrieb. Kein proprietärer Puffin-Handshake, keine MG-Umschaltung.
  AnalysisProfile.mgReplay ist für spätere lokale Auswertung reserviert.
  Keine EKG-Auswertung und keine medizinische Interpretation.

## Parser testen

Im Ordner iOS auf einem Mac ausführen:

    swiftc App/Measurement.swift Tests/main.swift -o /tmp/quwa-tests && /tmp/quwa-tests

Die synthetischen Testpakete prüfen 8/16-Bit-Puls, Energie, Intervalle,
fehlenden Kontakt und fehlerhafte Längen. Sie sind keine WHOOP-Gerätemessungen.
