import Foundation

/// A bundled voice for away team leaders: its folder name, reference clip, and fitting names.
struct LeaderVoice: Equatable {
    let id: String
    let profile: VoiceProfile
    let names: [String]
}

enum LeaderVoices {
    static func load(directory: URL) -> [LeaderVoice] {
        guard let entries = try? FileManager.default.contentsOfDirectory(
            at: directory,
            includingPropertiesForKeys: [.isDirectoryKey],
            options: [.skipsHiddenFiles]
        ) else { return [] }
        var out: [LeaderVoice] = []
        for sub in entries {
            var isDir: ObjCBool = false
            guard FileManager.default.fileExists(atPath: sub.path, isDirectory: &isDir), isDir.boolValue else { continue }
            guard let profile = VoiceProfile.load(directory: sub),
                  let rawNames = try? String(contentsOf: sub.appendingPathComponent("names.txt"), encoding: .utf8)
            else { continue }
            let names = rawNames.replacingOccurrences(of: "\r\n", with: "\n")
                .components(separatedBy: "\n")
                .map { $0.trimmingCharacters(in: .whitespaces) }
                .filter { !$0.isEmpty && !$0.hasPrefix("#") }
            guard !names.isEmpty else { continue }
            out.append(LeaderVoice(id: sub.lastPathComponent, profile: profile, names: names))
        }
        return out.sorted { $0.id < $1.id }
    }

    static func profile(for voice: String?, in voices: [LeaderVoice]) -> VoiceProfile? {
        guard let voice else { return nil }
        return voices.first { $0.id == voice }?.profile
    }
}

enum LeaderPicker {
    /// Used when no voices are bundled (they speak in Dax's voice).
    static let fallbackNames = [
        "Priya Okafor",
        "Hannah Lindholm",
        "Claire Morales",
        "Nadia Benali",
        "Tessa Kowalski",
        "Maya Takahashi",
        "Rachel Donovan",
        "Simone Boateng",
    ]

    static func pick(voices: [LeaderVoice], inUse: [TeamLeader], random: (Int) -> Int) -> TeamLeader {
        let usedNames = Set(inUse.map(\.name))
        guard !voices.isEmpty else {
            let free = fallbackNames.filter { !usedNames.contains($0) }
            let pool = free.isEmpty ? fallbackNames : free
            return TeamLeader(name: pool[random(pool.count)], voice: nil)
        }
        let usedVoices = Set(inUse.compactMap(\.voice))
        let freeVoices = voices.filter { !usedVoices.contains($0.id) }
        let voicePool = freeVoices.isEmpty ? voices : freeVoices
        let chosen = voicePool[random(voicePool.count)]
        let freeNames = chosen.names.filter { !usedNames.contains($0) }
        let namePool = freeNames.isEmpty ? chosen.names : freeNames
        return TeamLeader(name: namePool[random(namePool.count)], voice: chosen.id)
    }
}
