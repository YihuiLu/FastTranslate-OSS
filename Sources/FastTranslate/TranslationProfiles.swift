import SwiftUI

struct TranslationProfile: Identifiable, Codable, Equatable {
    let id: String
    var name: String
    var domain = ""
    var tone: TranslationTone
    var glossary = ""
    var preservedTerms = ""
    var recognitionHints: String?

    var recognitionHintsText: String {
        get { recognitionHints ?? "" }
        set { recognitionHints = newValue }
    }

    var speechPrompt: String {
        let words = recognitionHintsText.split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        return String(words.joined(separator: ", ").prefix(160))
    }

    var isBuiltIn: Bool { id == "general" || id == "business" }
    var displayName: String {
        let title = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return title.isEmpty ? "未命名配置" : title
    }

    var instructions: String {
        var prompt = tone.prompt
        let domain = domain.trimmingCharacters(in: .whitespacesAndNewlines)
        let glossary = glossary.trimmingCharacters(in: .whitespacesAndNewlines)
        let preservedTerms = preservedTerms.trimmingCharacters(in: .whitespacesAndNewlines)
        if !domain.isEmpty {
            prompt += "\n用以下行业背景判断已有内容的含义，不要自行补充事实：\n\(domain)"
        }
        if !glossary.isEmpty {
            prompt += "\n遵守以下术语表，按目标语言采用约定译法；没有译法的术语保持原文：\n\(glossary)"
        }
        if !preservedTerms.isEmpty {
            prompt += "\n以下词语与型号保持原样：\n\(preservedTerms)"
        }
        return prompt
    }
}

@MainActor
final class TranslationProfiles: ObservableObject {
    static let shared = TranslationProfiles()

    @Published private(set) var profiles: [TranslationProfile]
    @Published var activeID: String {
        didSet { defaults.set(activeID, forKey: "translationProfileID") }
    }

    private let defaults: UserDefaults

    var current: TranslationProfile {
        profiles.first { $0.id == activeID } ?? profiles[0]
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        let saved = defaults.data(forKey: "translationProfiles").flatMap {
            try? JSONDecoder().decode([TranslationProfile].self, from: $0)
        }
        let general = TranslationProfile(
            id: "general", name: "通用",
            tone: TranslationTone(rawValue: defaults.string(forKey: "tone") ?? "") ?? .natural,
            glossary: defaults.string(forKey: "glossary") ?? ""
        )
        let business = TranslationProfile(id: "business", name: "商务沟通", tone: .business, glossary: general.glossary)
        profiles = (saved?.contains { $0.id == general.id } == true ? saved : nil) ?? [general, business]
        activeID = defaults.string(forKey: "translationProfileID") ?? general.id
        if !profiles.contains(where: { $0.id == activeID }) { activeID = general.id }
    }

    func add() {
        let profile = TranslationProfile(id: UUID().uuidString, name: "新配置", tone: .natural)
        profiles.append(profile)
        activeID = profile.id
        save()
    }

    func removeCurrent() {
        let selected = current
        guard !selected.isBuiltIn else { return }
        activeID = "general"
        profiles.removeAll { $0.id == selected.id }
        save()
    }

    func binding<Value>(_ keyPath: WritableKeyPath<TranslationProfile, Value>) -> Binding<Value> {
        let selected = current
        return Binding {
            self.profiles.first { $0.id == selected.id }?[keyPath: keyPath] ?? selected[keyPath: keyPath]
        } set: { value in
            guard let index = self.profiles.firstIndex(where: { $0.id == selected.id }) else { return }
            self.profiles[index][keyPath: keyPath] = value
            self.save()
        }
    }

    @Published private var lastImport: (before: TranslationProfile, after: TranslationProfile)?

    var canUndoImport: Bool { lastImport?.after == current }

    func applyGlossary(_ parsed: Glossary, to original: TranslationProfile) throws {
        guard original == current, let index = profiles.firstIndex(where: { $0.id == original.id }) else {
            throw Glossary.Failure.edited
        }
        guard parsed.problem == nil else { throw Glossary.Failure.conflict }
        let file = try parsed.file.checked()
        var next = original
        next.glossary = file.terms.map(\.line).joined(separator: "\n")
        next.preservedTerms = file.preserved.joined(separator: "\n")
        guard next != original else { return }
        lastImport = (original, next)
        profiles[index] = next
        save()
    }

    func undoImport() {
        guard let lastImport, canUndoImport,
              let index = profiles.firstIndex(where: { $0.id == lastImport.after.id }) else { return }
        profiles[index] = lastImport.before
        self.lastImport = nil
        save()
    }

    private func save() {
        if let data = try? JSONEncoder().encode(profiles) {
            defaults.set(data, forKey: "translationProfiles")
        }
    }
}

struct TranslationProfilePicker: View {
    @ObservedObject var profiles = TranslationProfiles.shared

    var body: some View {
        Picker("翻译配置", selection: $profiles.activeID) {
            ForEach(profiles.profiles) { profile in
                Text(profile.displayName).tag(profile.id)
            }
        }
    }
}

struct TranslationServicePicker: View {
    @AppStorage("textProvider") private var active = TextProvider.custom
    @AppStorage("translationService") private var service = TranslationService.compatible

    var body: some View {
        Picker("翻译服务", selection: $service) {
            ForEach(TranslationService.allCases) {
                Text($0 == .compatible ? "通用 API · \(active.title)" : $0.title).tag($0)
            }
        }
    }
}
