import CorbelCore
import CoreGraphics
import Foundation
import os

/// Keeps the pointer out from behind the camera while it moves close to it.
///
/// macOS has no way to block the pointer, only to move it back. Doing that on the main thread took up to five
/// milliseconds, long enough to see it jump. This looks several thousand times a second, but only for a moment after
/// each movement near the camera.
final class EdgeGuard: Sendable {
    static let shared = EdgeGuard()

    private struct State {
        var edge: CameraEdge?
        var end = DispatchTime.now()
        var isRunning = false
    }

    private let state = OSAllocatedUnfairLock(initialState: State())
    private let queue = DispatchQueue(label: "corbel.edge", qos: .userInteractive)

    func watch(_ edge: CameraEdge) {
        let starts = state.withLock { state in
            state.edge = edge
            state.end = .now() + 0.1
            defer { state.isRunning = true }
            return !state.isRunning
        }
        if starts { queue.async { self.run() } }
    }

    func stop() { state.withLock { $0.edge = nil } }

    private func run() {
        // macOS ignores the mouse for a quarter of a second after an app has moved the pointer. Someone sliding along the
        // edge touches it all the time and would be stuck there.
        CGEventSource(stateID: .combinedSessionState)?.localEventsSuppressionInterval = 0
        while step() { usleep(100) }
    }

    /// False when there is nothing left to watch. Moving the pointer happens under the lock, so nothing moves it after `stop()`.
    private func step() -> Bool {
        state.withLock { state in
            guard let edge = state.edge, .now() < state.end else {
                state.isRunning = false
                return false
            }
            if let point = CGEvent(source: nil)?.location, let exit = edge.wayOut(from: point),
               !CGEventSource.buttonState(.combinedSessionState, button: .left),
               !CGEventSource.buttonState(.combinedSessionState, button: .right) {
                CGWarpMouseCursorPosition(exit)
            }
            return true
        }
    }
}
