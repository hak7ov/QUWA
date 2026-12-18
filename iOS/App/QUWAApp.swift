import SwiftUI
import CoreBluetooth

@main
struct QUWAApp: App {
    @StateObject private var radio = Radio()
    var body: some Scene {
        WindowGroup {
            NavigationStack {
                List {
                    Section {
                        Label(radio.status, systemImage: radio.online ? "checkmark.circle.fill" : "antenna.radiowaves.left.and.right")
                            .foregroundStyle(radio.online ? Color.mint : Color.secondary)
                        if let device = radio.selected {
                            Text(device.name ?? "WHOOP")
                            Button("Trennen", role: .destructive) { radio.disconnect() }
                        } else {
                            Button(radio.scanning ? "Suche stoppen" : "WHOOP suchen") {
                                if radio.scanning { radio.stop() } else { radio.scan() }
                            }.disabled(!radio.ready)
                            ForEach(radio.devices, id: \.identifier) { device in
                                Button("\(device.name ?? "WHOOP") · \(device.identifier.uuidString.prefix(6))") {
                                    radio.connect(device)
                                }
                            }
                        }
                    } header: { Text("Verbindung") }

                    if radio.online {
                        Section("Herzfrequenz") {
                            TimelineView(.periodic(from: .now, by: 1)) { context in
                                let fresh = radio.last.map { context.date.timeIntervalSince($0) < 10 } ?? false
                                VStack(alignment: .leading, spacing: 10) {
                                    HStack(alignment: .firstTextBaseline) {
                                        Image(systemName: "heart.fill").foregroundStyle(.pink)
                                        Text(fresh ? radio.pulse.map { String($0.bpm) } ?? "–" : "–")
                                            .font(.system(size: 56, weight: .bold, design: .rounded)).monospacedDigit()
                                        Text("BPM").foregroundStyle(.secondary)
                                    }
                                    Text(!fresh && radio.pulse != nil ? "Kein aktuelles Signal" : radio.feed)
                                        .font(.footnote)
                                }
                            }
                        }
                        BandData(radio: radio)
                        Section("Gerät") {
                            ForEach(["Familie","Modell","Firmware","Hardware","Software","Hersteller"], id: \.self) { key in
                                LabeledContent(key, value: radio.info[key] ?? "Nicht gemeldet")
                            }
                        }
                    }
                    Section {
                        Toggle("Diagnose", isOn: $radio.diagnosis)
                    } footer: {
                        Text("Vor dem Verbinden aktivieren. Die letzten 60 Ereignisse bleiben bis zum Ausschalten, zur nächsten Verbindung oder zum App-Ende im Speicher.")
                    }
                    if radio.diagnosis {
                        Section("Dienste und Merkmale") {
                            Text("R Lesen · N Notify · I Indicate · W Schreiben · W0 ohne Antwort").font(.caption)
                            rows(radio.gatt)
                        }
                        Section("Empfang · bis 32 Byte je Wert") {
                            rows(radio.events)
                        }
                    }
                }
                .navigationTitle("QUWA")
                .tint(.mint)
                .preferredColorScheme(.dark)
            }
        }
    }

    private func rows(_ values: [String]) -> some View {
        ForEach(Array(values.enumerated()), id: \.offset) { item in
            Text(item.element).font(.system(.caption, design: .monospaced)).textSelection(.enabled)
        }
    }
}

private struct BandData: View {
    @ObservedObject var radio: Radio
    @State private var start = Date().addingTimeInterval(-8*3600)
    @State private var end = Date()

    var body: some View {
        Section("Messwerte") {
            LabeledContent("Akku", value: radio.battery)
            TimelineView(.periodic(from: .now, by: 1)) { context in
                let rr = radio.rr
                let stats = rr.coverage(at: context.date)
                VStack(alignment: .leading, spacing: 6) {
                    Text("HRV · RMSSD aus 2A37")
                    if let reading = rr.latest {
                        Text("\(reading.ms, specifier: "%.1f") ms")
                            .font(.title2.monospacedDigit())
                        Text("Letzter Wert · \(reading.time.formatted(date: .numeric, time: .standard))")
                        if reading.stale(at: context.date) {
                            Label("Veraltet", systemImage: "clock.badge.exclamationmark")
                                .foregroundStyle(.orange)
                        }
                        Text("Messung · \(reading.count) RR · \(reading.pairs) Paare").font(.caption)
                    } else {
                        Text("Warte auf 30 RR-Intervalle und 15 zusammenhängende Paare")
                    }
                    Text("Fenster · \(stats.count)/60 RR · \(stats.pairs) Paare")
                    Text("Max. 120 s · nur empfangene RR-Intervalle").font(.caption)
                    if radio.diagnosis {
                        Text("RR gültig \(rr.accepted) · verworfen \(rr.rejected)\nPakete ohne RR \(rr.missing) · ungültig \(rr.invalidPackets)\nLücken vor neuen RR \(rr.gaps)")
                        if let last = rr.lastRR {
                            Text("Letztes RR · \(last.formatted(date: .numeric, time: .standard))")
                        }
                    }
                }
            }
        }
        Section {
            Text(radio.commandStatus)
            Text("Aktiv: " + radio.channels.sorted().joined(separator: ", ")).font(.caption)
            Button("WHOOP 5.0 · Hello senden") { radio.send(.hello) }
                .disabled(!radio.canQuery || radio.helloOK)
            Group {
                Button("Akku abfragen") { radio.send(.battery) }
                LabeledContent("Akku · unbestätigt", value: radio.tentativeBattery)
                Button("Speicherbereich lesen") { radio.send(.range) }
                Text(radio.pages).font(.caption)
                Button("Verlauf einmalig anfordern") { radio.send(.preview) }
                    .disabled(radio.previewStarted || !radio.channels.contains("FD4B0005"))
            }.disabled(!radio.helloOK || !radio.canQuery)
        } header: { Text("FD4B · experimentell") }
        footer: { Text("Nur mit Schreibbestätigung. Keine Löschfreigabe. Die Vorschau kann nach einem Block enden. Daten bleiben bis zur Trennung im Speicher.") }
        Section("Sensoren und Verlauf · unbestätigt") {
            Text(radio.sensor)
            Text("\(radio.history.count) von maximal 1500 Paketen")
            DisclosureGroup("Letzte 20 Pakete") {
                ForEach(Array(radio.history.suffix(20).reversed())) { s in
                    VStack(alignment: .leading) {
                        Text(s.time.formatted())
                        Text("K\(s.kind) · Puls-Kandidat: " + (s.candidate.map { String($0) } ?? "–"))
                    }.font(.caption)
                }
            }
            DisclosureGroup("Schlaffenster · manuelle Auswertung") {
                DatePicker("Von", selection: $start)
                DatePicker("Bis", selection: $end)
                let summary = NightWindow(radio.history, from: start, to: end)
                Text("\(summary.count) Puls-Kandidaten · Median " + (summary.median.map { String($0) } ?? "–"))
                Text("Bandzeit als Unixzeit angenommen. Schlafdauer und Phasen sind nicht nachgewiesen.").font(.caption)
            }
        }
        if radio.diagnosis {
            Section("Paketdiagnose · 5.0 / MG") {
                Text("Verworfene Header/CRC: \(radio.corrupt)")
                ForEach(radio.counts.keys.sorted(), id: \.self) { key in
                    LabeledContent(key, value: String(radio.counts[key] ?? 0))
                }
                Text("MG-Profil inaktiv. Unbekannte Signale bleiben unbewertet.").font(.caption)
            }
        }
    }
}
