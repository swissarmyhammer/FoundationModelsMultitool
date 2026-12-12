// A cache that computes the value of each key one time, for the work of the composition of the one schema.

import Synchronization

/// A cache of the values of a pure computation, by key, that runs the computation of a key one time.
///
/// The work of the GraphQL library (`GraphQL.parse`, `buildASTSchema`, `printSchema`) does not scale with threads:
/// each thread retains and releases the same shared objects, so 30 concurrent builds of one schema take about 100
/// times the time of one. A process that builds many registries over the same groups, for example a test run, does
/// that work one time here, and every other caller, concurrent or later, reads the value. A caller that waits for the
/// computation of the same key does not run it again. A caller of another key does not wait for it.
///
/// The cache keeps at most ``capacity`` keys: when it is full, the next new key starts it again empty.
final class OnceCache<Key: Hashable & Sendable, Value: Sendable>: Sendable {
    /// The value of one key. It is made empty when the key is first asked for, and filled by the first computation.
    private final class Slot: Sendable {
        /// The value, or `nil` before the computation ends.
        let value = Mutex<Value?>(nil)
    }

    /// The number of keys that the cache keeps.
    let capacity: Int

    /// The slot of each key.
    private let slots = Mutex<[Key: Slot]>([:])

    /// The number of computations that this cache has run.
    private let computations = Atomic<Int>(0)

    /// The number of computations that this cache has run, for a test that proves that a computation runs one time.
    var builds: Int {
        computations.load(ordering: .relaxed)
    }

    /// Makes an empty cache.
    ///
    /// - Parameter capacity: The number of keys to keep. The default is 256: a host has a few groups, so the limit
    ///   only stops a process that makes an unbounded number of different groups from growing.
    init(capacity: Int = 256) {
        self.capacity = capacity
    }

    /// Gives the value of a key, and computes it only when no caller computed it before.
    ///
    /// - Parameters:
    ///   - key: The key.
    ///   - compute: The computation of the value of the key. It runs at most one time for the key.
    /// - Returns: The value.
    func value(for key: Key, compute: () -> Value) -> Value {
        let slot = slots.withLock { slots in
            if let slot = slots[key] {
                return slot
            }
            if slots.count >= capacity {
                slots.removeAll()
            }
            let slot = Slot()
            slots[key] = slot
            return slot
        }
        return slot.value.withLock { value in
            if let value {
                return value
            }
            computations.add(1, ordering: .relaxed)
            let computed = compute()
            value = computed
            return computed
        }
    }
}
