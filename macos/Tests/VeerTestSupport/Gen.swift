import Foundation

// A small property-testing harness: seeded generators, `forAll` and shrinking. No dependency.
// Runs are deterministic: the seed comes from VEER_PROPERTY_SEED or a fixed default, and a failure
// names the seed and case that reproduce it. VEER_PROPERTY_DEEP=1 runs 25 times as many cases.

/// SplitMix64: small, fast, and the same sequence on every machine for a given seed.
public struct SplitMix64: RandomNumberGenerator {
    private var state: UInt64

    public init(seed: UInt64) { state = seed }

    public mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var mixed = state
        mixed = (mixed ^ (mixed >> 30)) &* 0xBF58_476D_1CE4_E5B9
        mixed = (mixed ^ (mixed >> 27)) &* 0x94D0_49BB_1331_11EB
        return mixed ^ (mixed >> 31)
    }
}

/// A way to make random values of `T`.
public struct Gen<T> {
    public let run: (inout SplitMix64) -> T

    public init(_ run: @escaping (inout SplitMix64) -> T) { self.run = run }

    public func map<U>(_ transform: @escaping (T) -> U) -> Gen<U> { Gen<U> { transform(run(&$0)) } }

    public func flatMap<U>(_ transform: @escaping (T) -> Gen<U>) -> Gen<U> { Gen<U> { transform(run(&$0)).run(&$0) } }

    /// An array of `count` values (a count from the range for each array).
    public func array(_ count: ClosedRange<Int>) -> Gen<[T]> {
        Gen<[T]> { rng in (0 ..< Int.random(in: count, using: &rng)).map { _ in run(&rng) } }
    }

    public static func element(_ items: [T]) -> Gen<T> {
        precondition(!items.isEmpty)
        return Gen { items[Int.random(in: 0 ..< items.count, using: &$0)] }
    }

    public static func oneOf(_ gens: [Gen<T>]) -> Gen<T> {
        precondition(!gens.isEmpty)
        return Gen { gens[Int.random(in: 0 ..< gens.count, using: &$0)].run(&$0) }
    }

    public static func constant(_ value: T) -> Gen<T> { Gen { _ in value } }
}

extension Gen where T == Int {
    public static func int(_ range: ClosedRange<Int>) -> Gen<Int> { Gen { Int.random(in: range, using: &$0) } }
}

extension Gen where T == String {
    /// Pieces from `parts` joined into one string.
    public static func joined(_ parts: [String], count: ClosedRange<Int>, separator: String = "") -> Gen<String> {
        Gen<String>.element(parts).array(count).map { $0.joined(separator: separator) }
    }
}

/// A case the property rejected, after shrinking, with what reproduces it.
public struct Counterexample<T>: CustomStringConvertible {
    public let value: T
    public let reason: String
    public let seed: UInt64
    public let caseIndex: Int

    public var description: String { "\(reason)\n  value: \(value)\n  seed \(seed), case \(caseIndex) (VEER_PROPERTY_SEED=\(seed))" }
}

public enum Property {
    public static var seed: UInt64 {
        ProcessInfo.processInfo.environment["VEER_PROPERTY_SEED"].flatMap { UInt64($0) } ?? 0x5EED_2026_1208
    }

    public static func cases(_ count: Int) -> Int {
        ProcessInfo.processInfo.environment["VEER_PROPERTY_DEEP"] == "1" ? count * 25 : count
    }

    /// Checks `property` on `count` generated values. It returns nil when a value holds, or why
    /// not. A failing value is shrunk while a smaller candidate from `shrink` still fails.
    public static func forAll<T>(_ gen: Gen<T>, count: Int = 200, shrink: (T) -> [T] = { _ in [] },
                                 _ property: (T) -> String?) -> Counterexample<T>? {
        let seed = seed
        var rng = SplitMix64(seed: seed)
        for index in 0 ..< cases(count) {
            var value = gen.run(&rng)
            guard var reason = property(value) else { continue }
            var improved = true
            while improved {
                improved = false
                for candidate in shrink(value) {
                    if let smaller = property(candidate) {
                        value = candidate
                        reason = smaller
                        improved = true
                        break
                    }
                }
            }
            return Counterexample(value: value, reason: reason, seed: seed, caseIndex: index)
        }
        return nil
    }

    /// Shrinks an array by dropping one element at a time.
    public static func dropOne<E>(_ items: [E]) -> [[E]] {
        items.indices.map { index in
            var copy = items
            copy.remove(at: index)
            return copy
        }
    }

    /// Shrinks a string by dropping one character at a time.
    public static func dropOneCharacter(_ text: String) -> [String] {
        dropOne(Array(text)).map { String($0) }
    }
}
