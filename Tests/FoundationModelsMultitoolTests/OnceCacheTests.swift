import Dispatch
import Testing

@testable import FoundationModelsMultitool

/// Coverage for the bound of `OnceCache`: the oldest computed key goes first, and a key that computes stays.
@Suite("OnceCacheTests", .timeLimit(.minutes(1)))
struct OnceCacheTests {
    /// The capacity of the default cache of the process.
    private static let defaultCapacity = 256

    /// A cache of the capacity 2 with the key `old` computed and the key `running` in its computation, and the key
    /// `new` asked for while `running` computes. The computation of `running` ends before the call returns.
    ///
    /// - Returns: The cache.
    private static func cacheWithARunningKey() -> OnceCache<String, Int> {
        let cache = OnceCache<String, Int>(capacity: 2)
        _ = cache.value(for: "old") { 1 }
        let started = DispatchSemaphore(value: 0)
        let release = DispatchSemaphore(value: 0)
        let finished = DispatchSemaphore(value: 0)
        DispatchQueue.global().async {
            _ = cache.value(for: "running") {
                started.signal()
                release.wait()
                return 2
            }
            finished.signal()
        }
        started.wait()
        _ = cache.value(for: "new") { 3 }
        release.signal()
        finished.wait()
        return cache
    }

    @Test("the key that computes at the bound is kept, so it is not computed again")
    func runningKeyIsKept() {
        let cache = Self.cacheWithARunningKey()
        let builds = cache.builds
        _ = cache.value(for: "running") { 2 }
        #expect(cache.builds == builds)
    }

    @Test("the oldest computed key at the bound is evicted, so it is computed again")
    func oldestComputedKeyIsEvicted() {
        let cache = Self.cacheWithARunningKey()
        let builds = cache.builds
        _ = cache.value(for: "old") { 1 }
        #expect(cache.builds == builds + 1)
    }

    @Test("the 257th key evicts the first key only")
    func oneKeyOverTheBoundEvictsOneKey() {
        let cache = OnceCache<Int, Int>(capacity: Self.defaultCapacity)
        for key in 0...Self.defaultCapacity {
            _ = cache.value(for: key) { key }
        }
        let builds = cache.builds
        _ = cache.value(for: 1) { 1 }
        #expect(cache.builds == builds)
    }

    @Test("the first key is computed again after the 257th key")
    func firstKeyIsEvictedAfterTheBound() {
        let cache = OnceCache<Int, Int>(capacity: Self.defaultCapacity)
        for key in 0...Self.defaultCapacity {
            _ = cache.value(for: key) { key }
        }
        let builds = cache.builds
        _ = cache.value(for: 0) { 0 }
        #expect(cache.builds == builds + 1)
    }
}
