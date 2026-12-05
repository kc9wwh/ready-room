import Foundation

/// Whether the COMMS panel was out when Ready Room last ran, so a relaunch (every install is one) puts a docked
/// panel back.
struct PanelMemory {
    static let standard = PanelMemory(defaults: .standard)
    let defaults: UserDefaults
    var key = "commsPanelOpen"

    var wasOpen: Bool {
        get { defaults.bool(forKey: key) }
        nonmutating set { defaults.set(newValue, forKey: key) }
    }
}
