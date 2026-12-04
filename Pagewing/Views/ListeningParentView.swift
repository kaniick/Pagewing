import AVFoundation
import Speech
import SwiftUI
import PagewingCore

/// Parent area: how forgiving the read-along is for one child, the free "I read it" button,
/// and whether this device is ready for offline speech recognition.
struct ListeningParentView: View {
    @Environment(AppModel.self) private var model
    let childID: UUID
    @State private var status = SpeechReader.onDeviceStatus()

    var body: some View {
        if let child = model.child(childID) {
            List {
                Section {
                    Picker("How forgiving", selection: Binding(
                        get: { model.child(childID)?.readingLeniency.map(Choice.fixed) ?? .automatic },
                        set: { choice in
                            switch choice {
                            case .automatic: model.setListening(leniency: .some(nil), for: childID)
                            case .fixed(let l): model.setListening(leniency: .some(l), for: childID)
                            }
                        })) {
                        Text("Automatic (\(Leniency.automatic(forLevel: child.level).label) at level \(child.level))").tag(Choice.automatic)
                        ForEach(Leniency.allCases, id: \.self) { l in Text(l.label).tag(Choice.fixed(l)) }
                    }
                    .pickerStyle(.inline)
                    .labelsHidden()
                } header: {
                    Text("How forgiving listening is")
                } footer: {
                    Text("\(child.effectiveLeniency.label): \(child.effectiveLeniency.summary) Automatic uses Easy for levels 1–6 and Normal from level 7.")
                }

                Section {
                    Toggle("Show “I read it” button", isOn: Binding(get: { model.child(childID)?.showIReadIt ?? true },
                                                                  set: { model.setListening(showIReadIt: $0, for: childID) }))
                } header: {
                    Text("When \(child.firstName) is stuck")
                } footer: {
                    Text("Appears after a few seconds of trying a word. It’s free (doesn’t use a skip), moves to the next word, and never shows a “wrong”. Hear word and Skip word work as before.")
                }

                Section {
                    LabeledContent("Offline speech", value: status.ready ? "Ready (\(status.language))" : "Not set up yet")
                    LabeledContent("Speech permission", value: speechPermission)
                    LabeledContent("Microphone", value: micPermission)
                    if !status.ready {
                        Text("To set it up: open Settings › General › Keyboard, turn on Enable Dictation, and check Dictation Languages includes English. Stay on Wi-Fi for a few minutes while the iPhone downloads it, then come back here.")
                            .font(.footnote)
                    }
                    Button("Check again") { status = SpeechReader.onDeviceStatus() }
                } header: {
                    Text("This device")
                } footer: {
                    Text("Listening happens entirely on this device. \(child.firstName)’s voice is never recorded, saved or sent anywhere.")
                }
            }
            .navigationTitle("Reading & listening")
        }
    }

    enum Choice: Hashable { case automatic, fixed(Leniency) }

    private var speechPermission: String {
        switch SFSpeechRecognizer.authorizationStatus() {
        case .authorized: "Allowed"
        case .denied, .restricted: "Off (Settings › Pagewing)"
        default: "Asked when reading starts"
        }
    }

    private var micPermission: String {
        switch AVAudioApplication.shared.recordPermission {
        case .granted: "Allowed"
        case .denied: "Off (Settings › Pagewing)"
        default: "Asked when reading starts"
        }
    }
}
