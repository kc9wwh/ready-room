import AppKit
import Combine
import SwiftUI

/// What the task flyout is showing.
enum TodoFlyoutTarget: Equatable {
    case detail(UUID)
    case new
    case backlog
    case backlogDetail(UUID)
}

/// Shared by the TASKS rows and the flyout: which mode is open.
@MainActor
final class TodoFlyoutState: ObservableObject {
    @Published var target: TodoFlyoutTarget?

    /// The same target again closes the flyout; another one switches to it.
    func toggle(_ t: TodoFlyoutTarget) { target = target == t ? nil : t }
    func open(_ t: TodoFlyoutTarget) { target = t }
    func close() { target = nil }
}
