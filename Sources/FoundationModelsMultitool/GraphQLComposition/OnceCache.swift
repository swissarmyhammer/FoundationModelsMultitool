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
/// The cache keeps at most ``capacity`` keys: when it is full, the next new key evicts the oldest key whose value is
/// computed. A key whose computation runs is never evicted, so a concurrent caller never computes it again (when
/// every key is computing, the cache grows past ``capacity`` until one ends).
///
/// The computation of a value must stay synchronous and short: a caller of the same key waits for it on a lock, and
/// that blocks a thread of the cooperative pool.
final class OnceCache<Key: Hashable & Sendable, Value: Sendable>: Sendable {
    /// The value of one key. It is made empty when the key is first asked for, and filled by the first computation.
    private final class Slot: Sendable {
        /// The value, or `nil` before the computation ends.
        let value = Mutex<Value?>(nil)
    }

    /// The number of keys that the cache keeps.
    let capacity: Int

    /// The slot of each key, and the keys in the order of their first request.
    private struct Table {
        /// The slot of each key.
        var slots: [Key: Slot] = [:]

        /// The keys, the oldest first.
        var order: [Key] = []
    }

    /// The table of the cache.
    private let table = Mutex(Table())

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
        let slot = table.withLock { table in
            if let slot = table.slots[key] {
                return slot
            }
            if table.slots.count >= capacity {
                Self.evictOldestComputed(from: &table)
            }
            let slot = Slot()
            table.slots[key] = slot
            table.order.append(key)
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

    /// Removes the oldest key whose value is computed. A slot whose computation runs holds its lock, so the lock is
    /// only tried, and that slot stays.
    ///
    /// - Parameter table: The table of the cache.
    private static func evictOldestComputed(from table: inout Table) {
        let index = table.order.firstIndex { key in
            table.slots[key]?.value.withLockIfAvailable { value in value != nil } ?? false
        }
        guard let index else {
            return
        }
        table.slots[table.order[index]] = nil
        table.order.remove(at: index)
    }
}
