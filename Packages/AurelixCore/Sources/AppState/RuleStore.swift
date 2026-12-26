import AurelixShared
import Foundation

@MainActor
public final class RuleStore: ObservableObject {
    @Published public private(set) var rules: [CustomRule] = []

    private let paths: AppPaths

    public init(paths: AppPaths = .default) {
        self.paths = paths
        load()
    }

    public var enabledRules: [CustomRule] {
        rules.filter(\.isEnabled)
    }

    public func load() {
        guard let data = try? Data(contentsOf: paths.customRulesFile) else {
            rules = []
            return
        }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        if let decoded = try? decoder.decode([CustomRule].self, from: data) {
            rules = decoded
        }
    }

    /// Inserts a new rule at the top (highest priority) or updates an existing rule
    /// with the same `(matchType, value)` pair, re-enabling it and moving it to the top.
    @discardableResult
    public func upsert(
        matchType: CustomRuleMatchType,
        value: String,
        action: CustomRuleAction
    ) -> CustomRule {
        let normalizedKey = value.lowercased()
        if let idx = rules.firstIndex(where: {
            $0.matchType == matchType && $0.value.lowercased() == normalizedKey
        }) {
            var existing = rules.remove(at: idx)
            existing.action = action
            existing.isEnabled = true
            rules.insert(existing, at: 0)
            persist()
            return existing
        }

        let created = CustomRule(
            matchType: matchType,
            value: value,
            action: action,
            isEnabled: true
        )
        rules.insert(created, at: 0)
        persist()
        return created
    }

    public func toggleEnabled(id: UUID) {
        guard let idx = rules.firstIndex(where: { $0.id == id }) else { return }
        rules[idx].isEnabled.toggle()
        persist()
    }

    public func updateAction(id: UUID, action: CustomRuleAction) {
        guard let idx = rules.firstIndex(where: { $0.id == id }) else { return }
        guard rules[idx].action != action else { return }
        rules[idx].action = action
        persist()
    }

    public func delete(id: UUID) {
        let before = rules.count
        rules.removeAll { $0.id == id }
        if rules.count != before {
            persist()
        }
    }

    public func clearAll() {
        guard !rules.isEmpty else { return }
        rules = []
        persist()
    }

    private func persist() {
        do {
            try paths.ensureDirectoriesExist()
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            encoder.dateEncodingStrategy = .iso8601
            let data = try encoder.encode(rules)
            try data.write(to: paths.customRulesFile, options: .atomic)
        } catch {
            // Best-effort local persistence; in-memory state remains authoritative for this session.
        }
    }
}
