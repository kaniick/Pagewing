import SwiftUI
import PagewingCore

struct ChildEditorView: View {
    let onSave: (ChildProfile) -> Void
    private let isNew: Bool
    @State private var child: ChildProfile
    @State private var interestsText: String
    @State private var levelTouched = false

    init(child: ChildProfile?, onSave: @escaping (ChildProfile) -> Void) {
        self.onSave = onSave
        isNew = child == nil
        let c = child ?? ChildProfile(firstName: "", age: 6)
        _child = State(initialValue: c)
        _interestsText = State(initialValue: c.interests.joined(separator: ", "))
    }

    var body: some View {
        Form {
            Section {
                TextField("First name", text: $child.firstName)
                    .textContentType(.givenName)
                    .autocorrectionDisabled()
                Stepper("Age \(child.age)", value: $child.age, in: 4...16)
                    .onChange(of: child.age) { _, age in
                        if isNew && !levelTouched { child.level = Level.suggested(forAge: age) }
                    }
            } header: {
                Text("Reader")
            } footer: {
                Text("First name only. Pagewing never needs a last name, birthday or photo.")
            }

            Section {
                Picker("Reading level", selection: Binding(get: { child.level }, set: { child.level = $0; levelTouched = true })) {
                    ForEach(Level.all) { lv in
                        Text("\(lv.emoji) \(lv.title) (\(lv.ageLabel))").tag(lv.number)
                    }
                }
                Toggle("Lock this level", isOn: $child.levelLocked)
            } header: {
                Text("Level")
            } footer: {
                Text("Readers move up automatically after enough 2-star stories unless the level is locked.")
            }

            Section {
                TextField("dinosaurs, soccer, space, baking", text: $interestsText, axis: .vertical)
            } header: {
                Text("Interests")
            } footer: {
                Text("Used only for personalised stories in Story Studio.")
            }

            Section("Reading text") {
                Picker("Font", selection: $child.font) {
                    ForEach(FontChoice.allCases, id: \.self) { Text($0.label).tag($0) }
                }
                VStack(alignment: .leading) {
                    Text(verbatim: "Text size \(Int(child.textScale * 100))%")
                    Slider(value: $child.textScale, in: 0.8...1.5, step: 0.1)
                }
                Text("The quick brown fox jumps over the lazy dog.")
                    .font(PWFont.reading(child.font, size: 22 * child.textScale))
                    .lineSpacing(PWFont.lineGap(child.font, size: 22))
            }

            Section {
                ThemePicker(selection: $child.theme)
                    .padding(.vertical, 4)
            } header: {
                Text("Colour theme")
            } footer: {
                Text("Night is a calm, dim theme for bedtime reading. Readers can also change this from the Aa button.")
            }

            RewardSettingsSection(rewards: $child.rewards, level: child.level)
        }
        .pwList()
        .navigationTitle(isNew ? "New reader" : child.firstName)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("Save") {
                    var c = child
                    c.interests = interestsText.split(separator: ",").map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
                    onSave(c)
                }
                .disabled(child.firstName.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
    }
}

struct RewardSettingsSection: View {
    @Binding var rewards: RewardSettings
    let level: Int

    var body: some View {
        Section {
            Toggle("Screen time", isOn: $rewards.screenTimeEnabled)
            Toggle("Pocket money", isOn: $rewards.moneyEnabled)
            if rewards.screenTimeEnabled {
                Stepper("Level \(level): \(rewards.minutes(forLevel: level)) min per story",
                        value: perLevel(\.minutesPerLevel), in: 0...120)
                Stepper("Daily max \(rewards.dailyMaxMinutes) min", value: $rewards.dailyMaxMinutes, in: 0...600, step: 5)
            }
            if rewards.moneyEnabled {
                Stepper("Level \(level): " + money(rewards.cents(forLevel: level)) + " per story",
                        value: perLevel(\.centsPerLevel), in: 0...2000, step: 5)
                Stepper("Daily max " + money(rewards.dailyMaxCents), value: $rewards.dailyMaxCents, in: 0...10_000, step: 25)
            }
            if rewards.screenTimeEnabled || rewards.moneyEnabled {
                Stepper("First-try bonus +" + String(rewards.firstTryBonusPercent) + "%", value: $rewards.firstTryBonusPercent, in: 0...200, step: 10)
                Toggle("Rereads earn rewards", isOn: $rewards.rewardRereads)
                NavigationLink("Amounts for every level") { PerLevelRewardsView(rewards: $rewards) }
            }
        } header: {
            Text("Rewards")
        } footer: {
            Text("Stars, XP, trophies and avatars are always on. The first-try bonus applies when every question is right the first time. Screen time is a tally you grant yourself; Pagewing doesn’t control other apps.")
        }
    }

    private func perLevel(_ path: WritableKeyPath<RewardSettings, [Int]>) -> Binding<Int> {
        Binding(
            get: {
                let arr = rewards[keyPath: path]
                return arr.indices.contains(level - 1) ? arr[level - 1] : 0
            },
            set: { value in
                var arr = rewards[keyPath: path]
                while arr.count < Level.count { arr.append(arr.last ?? 0) }
                arr[level - 1] = value
                rewards[keyPath: path] = arr
            })
    }

    private func money(_ cents: Int) -> String {
        RewardEngine.formatMoney(cents: cents, currencyCode: rewards.currencyCode)
    }
}

struct PerLevelRewardsView: View {
    @Binding var rewards: RewardSettings

    var body: some View {
        Form {
            ForEach(Level.all) { lv in
                Section("\(lv.emoji) \(lv.title)") {
                    if rewards.screenTimeEnabled {
                        Stepper("\(rewards.minutes(forLevel: lv.number)) min per story", value: binding(\.minutesPerLevel, lv.number), in: 0...120)
                    }
                    if rewards.moneyEnabled {
                        Stepper(RewardEngine.formatMoney(cents: rewards.cents(forLevel: lv.number), currencyCode: rewards.currencyCode) + " per story",
                                value: binding(\.centsPerLevel, lv.number), in: 0...2000, step: 5)
                    }
                }
            }
        }
        .pwList()
        .navigationTitle("Rewards by level")
    }

    private func binding(_ path: WritableKeyPath<RewardSettings, [Int]>, _ level: Int) -> Binding<Int> {
        Binding(
            get: {
                let arr = rewards[keyPath: path]
                return arr.indices.contains(level - 1) ? arr[level - 1] : 0
            },
            set: { value in
                var arr = rewards[keyPath: path]
                while arr.count < Level.count { arr.append(arr.last ?? 0) }
                arr[level - 1] = value
                rewards[keyPath: path] = arr
            })
    }
}
