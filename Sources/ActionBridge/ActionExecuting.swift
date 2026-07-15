import Foundation

/// Executes a `GestureAction`. Kept as a protocol so tests (and the CLI
/// tools) never have to actually launch apps, run Shortcuts, or synthesize
/// keystrokes — they inject `RecordingActionExecutor` instead.
public protocol ActionExecuting: AnyObject, Sendable {
    func perform(_ action: GestureAction)
}

/// Records every action it's asked to perform instead of executing it.
/// This is the executor used throughout the test suite and is safe to use
/// as the app's default until real app-launching/Shortcuts/keystroke
/// integration is wired up.
public final class RecordingActionExecutor: ActionExecuting, @unchecked Sendable {
    private let lock = NSLock()
    private var _performedActions: [GestureAction] = []

    public init() {}

    public var performedActions: [GestureAction] {
        lock.lock()
        defer { lock.unlock() }
        return _performedActions
    }

    public func perform(_ action: GestureAction) {
        lock.lock()
        _performedActions.append(action)
        lock.unlock()
        print("[RecordingActionExecutor] would perform: \(action)")
    }

    public func reset() {
        lock.lock()
        _performedActions.removeAll()
        lock.unlock()
    }
}
