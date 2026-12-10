import Foundation

/// Fixed-capacity FIFO. Appending past capacity drops the oldest element in
/// O(1) instead of `removeFirst`'s O(n) shift, so per-cycle history updates do
/// not allocate or memmove on the main actor.
public struct RingBuffer<Element>: Sendable where Element: Sendable {
    public let capacity: Int
    private var storage: [Element?]
    private var head: Int = 0
    private var count: Int = 0

    public init(capacity: Int) {
        self.capacity = max(1, capacity)
        self.storage = Array(repeating: nil, count: self.capacity)
    }

    public var isEmpty: Bool { count == 0 }

    public var last: Element? {
        guard count > 0 else { return nil }
        let idx: Int
        if count == capacity {
            idx = (head + capacity - 1) % capacity
        } else {
            idx = head + count - 1
        }
        return storage[idx]
    }

    public mutating func append(_ element: Element) {
        if count < capacity {
            storage[(head + count) % capacity] = element
            count += 1
        } else {
            storage[head] = element
            head = (head + 1) % capacity
        }
    }

    /// Oldest-to-newest snapshot. Copies into a fresh array; call only when
    /// publishing a UI snapshot, never inside a render loop.
    public var values: [Element] {
        guard count > 0 else { return [] }
        var out: [Element] = []
        out.reserveCapacity(count)
        for offset in 0..<count {
            if let element = storage[(head + offset) % capacity] {
                out.append(element)
            }
        }
        return out
    }

    public mutating func removeAll() {
        storage = Array(repeating: nil, count: capacity)
        head = 0
        count = 0
    }
}
