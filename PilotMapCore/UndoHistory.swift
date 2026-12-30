import Foundation

public struct UndoHistory<State: Equatable & Sendable>: Sendable {
    public struct Entry: Sendable {
        public let label: String
        public let state: State
        public let timestamp: Date
        public let coalesceKey: String?

        public init(label: String, state: State, timestamp: Date = Date(), coalesceKey: String? = nil) {
            self.label = label
            self.state = state
            self.timestamp = timestamp
            self.coalesceKey = coalesceKey
        }
    }

    public private(set) var past: [Entry] = []
    public private(set) var future: [Entry] = []
    public let maxSteps: Int

    public init(maxSteps: Int = 150) {
        self.maxSteps = maxSteps
    }

    public var canUndo: Bool { !past.isEmpty }
    public var canRedo: Bool { !future.isEmpty }
    public var undoActionName: String? { past.last?.label }
    public var redoActionName: String? { future.last?.label }

    public mutating func record(
        previousState: State,
        label: String,
        coalesceKey: String? = nil,
        coalesceWindow: TimeInterval = 0.65,
        now: Date = Date()
    ) {
        if let coalesceKey,
           let last = past.last,
           last.coalesceKey == coalesceKey,
           now.timeIntervalSince(last.timestamp) <= coalesceWindow {
            past[past.count - 1] = Entry(label: label, state: last.state, timestamp: now, coalesceKey: coalesceKey)
        } else {
            past.append(Entry(label: label, state: previousState, timestamp: now, coalesceKey: coalesceKey))
            if past.count > maxSteps {
                past.removeFirst(past.count - maxSteps)
            }
        }
        future.removeAll()
    }

    public mutating func undo(current: State) -> (state: State, label: String)? {
        guard let entry = past.popLast() else { return nil }
        future.append(Entry(label: entry.label, state: current))
        if future.count > maxSteps {
            future.removeFirst(future.count - maxSteps)
        }
        return (entry.state, entry.label)
    }

    public mutating func redo(current: State) -> (state: State, label: String)? {
        guard let entry = future.popLast() else { return nil }
        past.append(Entry(label: entry.label, state: current))
        if past.count > maxSteps {
            past.removeFirst(past.count - maxSteps)
        }
        return (entry.state, entry.label)
    }

    public mutating func clear() {
        past.removeAll()
        future.removeAll()
    }
}
