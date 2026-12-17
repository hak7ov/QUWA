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
