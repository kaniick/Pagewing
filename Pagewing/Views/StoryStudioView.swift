import SwiftUI
import PagewingCore

/// Parents write personalised stories with an AI service they choose, then review them
/// before they appear on the child's shelf.
struct StoryStudioView: View {
    @Environment(\.pw) private var pw
    @Environment(AppModel.self) private var model
    @State private var baseURL = ""
    @State private var modelName = ""
    @State private var apiKey = ""
    @State private var includeName = true
    @State private var childID: UUID?
    @State private var genre: Genre = .fiction
    @State private var topic = ""
    @State private var level = 1
    @State private var generating = false
    @State private var error: String?
    @State private var loaded = false

    var body: some View {
        Form {
            Section {
                if model.children.isEmpty {
                    Text("Add a reader first.").foregroundStyle(.secondary)
                } else {
                    Picker("For", selection: $childID) {
                        ForEach(model.children) { Text("\($0.avatar) \($0.firstName)").tag(Optional($0.id)) }
                    }
                    .onChange(of: childID) { _, id in
                        if let id, let c = model.child(id) { level = c.level }
                    }
                    Picker("Kind", selection: $genre) {
                        ForEach(Genre.allCases, id: \.self) { Text($0.label).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    Picker("Level", selection: $level) {
                        ForEach(Level.all) { Text("\($0.emoji) \($0.title)").tag($0.number) }
                    }
                    TextField("Idea (optional): a trip to the aquarium, how volcanoes work…", text: $topic, axis: .vertical)
                    Button {
                        Task { await generate() }
                    } label: {
                        HStack {
                            if generating { ProgressView() }
                            Text(generating ? "Writing…" : "Write a story")
                        }
                    }
                    .disabled(generating || childID == nil || (apiKey.isEmpty && !isLocalServer))
                    if let error {
                        Text(error).font(.footnote).foregroundStyle(pw.danger)
                    }
                }
            } header: {
                Text("New personalised story")
            } footer: {
                Text("Every story is checked against Pagewing’s rules (kid-safe, no pork) and waits here until you approve it.")
            }

            if !model.pendingStories.isEmpty {
                Section("Waiting for your review") {
                    ForEach(model.pendingStories) { story in
                        NavigationLink {
                            StoryPreviewView(story: story)
                        } label: {
                            storyRow(story)
                        }
                    }
                }
            }

            if !model.approvedStories.isEmpty {
                Section("On the shelf") {
                    ForEach(model.approvedStories) { story in
                        NavigationLink {
                            StoryPreviewView(story: story)
                        } label: {
                            storyRow(story)
                        }
                    }
                }
            }

            Section {
                TextField("https://api.openai.com/v1", text: $baseURL)
                    .keyboardType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled()
                TextField("Model, e.g. gpt-4o-mini", text: $modelName)
                    .textInputAutocapitalization(.never).autocorrectionDisabled()
                SecureField("API key", text: $apiKey)
                    .textInputAutocapitalization(.never).autocorrectionDisabled()
                Toggle("Use first names in stories", isOn: $includeName)
                Button("Save settings") { saveSettings() }
            } header: {
                Text("AI service")
            } footer: {
                Text("Works with any OpenAI-compatible service (OpenAI, OpenRouter, or a local Ollama or LM Studio server). The key is kept in this device’s Keychain. Only the first name (if allowed), age, level, interests and your idea are sent. Pagewing works fully without this.")
            }
        }
        .pwList()
        .navigationTitle("Story Studio")
        .onAppear(perform: load)
    }

    private var isLocalServer: Bool {
        guard let host = URL(string: baseURL)?.host else { return false }
        return host == "localhost" || host == "127.0.0.1" || host.hasSuffix(".local")
    }

    private func storyRow(_ story: Story) -> some View {
        HStack {
            Text(story.emoji).font(.title)
            VStack(alignment: .leading) {
                Text(story.title).font(.headline)
                let name = story.childID.flatMap { model.child($0)?.firstName } ?? ""
                Text("\(name) · Level \(story.level) · \(story.genre.label)").font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    private func load() {
        guard !loaded else { return }
        loaded = true
        let ai = model.settings.ai
        baseURL = ai.baseURL
        modelName = ai.model
        includeName = ai.includeFirstName
        apiKey = AIKey.value
        if childID == nil, let first = model.children.first {
            childID = first.id
            level = first.level
        }
    }

    private func saveSettings() {
        var s = model.settings
        s.ai = AIStorySettings(baseURL: baseURL.trimmingCharacters(in: .whitespacesAndNewlines),
                               model: modelName.trimmingCharacters(in: .whitespacesAndNewlines),
                               includeFirstName: includeName)
        model.update(settings: s)
        AIKey.set(apiKey)
    }

    private func generate() async {
        guard let childID, let child = model.child(childID) else { return }
        saveSettings()
        error = nil
        generating = true
        defer { generating = false }
        let request = StoryRequest(childName: includeName ? child.firstName : nil, childID: child.id, age: child.age,
                                   level: level, interests: child.interests, topic: topic, genre: genre)
        let generator = OpenAICompatibleGenerator(baseURL: model.settings.ai.baseURL, model: model.settings.ai.model, apiKey: AIKey.value)
        do {
            let story = try await generator.generate(request)
            model.addGenerated(story)
            topic = ""
        } catch {
            self.error = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
        }
    }
}

struct StoryPreviewView: View {
    @Environment(\.pw) private var pw
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let story: Story

    var body: some View {
        List {
            Section {
                CoverArt(story: story, height: 140)
                    .listRowInsets(EdgeInsets())
                Text(story.summary).font(.subheadline)
            }
            ForEach(Array(story.pages.enumerated()), id: \.offset) { i, page in
                Section("Page \(i + 1)") { Text(page) }
            }
            Section("Questions") {
                ForEach(Array(story.questions.enumerated()), id: \.offset) { _, q in
                    VStack(alignment: .leading, spacing: 4) {
                        Text(q.prompt).font(.headline)
                        ForEach(Array(q.choices.enumerated()), id: \.offset) { j, c in
                            Label(c, systemImage: j == q.answer ? "checkmark.circle.fill" : "circle")
                                .foregroundStyle(j == q.answer ? pw.success : .secondary)
                        }
                    }
                }
            }
            Section {
                if story.approved != true {
                    Button("Approve and add to the shelf") {
                        model.approve(storyID: story.id)
                        dismiss()
                    }
                }
                Button(story.approved == true ? "Remove from the shelf" : "Discard", role: .destructive) {
                    model.deleteGenerated(storyID: story.id)
                    dismiss()
                }
            }
        }
        .pwList()
        .navigationTitle(story.title)
        .navigationBarTitleDisplayMode(.inline)
    }
}
