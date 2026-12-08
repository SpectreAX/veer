import Foundation
import Testing
@testable import VeerProxy
import VeerTestSupport

/// `SerialWork` runs tasks one at a time in submission order, with zero overlap, and `finish()`
/// waits until every submitted item has completed.
@MainActor struct SerialWorkPropertyTests {
    @Test func submittedTasksRunStrictlyInFIFOOrderWithoutOverlap() async {
        var rng = SplitMix64(seed: Property.seed)
        let delayGen = Gen<Int>.int(0 ... 3).array(1 ... 12)
        let runs = Property.cases(80)

        for iteration in 0 ..< runs {
            let delays = delayGen.run(&rng)
            let work = SerialWork()
            var log: [String] = []
            var active = 0
            var overlapped = false

            for (index, ms) in delays.enumerated() {
                work.add {
                    active += 1
                    if active > 1 { overlapped = true }
                    log.append("start-\(index)")
                    if ms > 0 { try? await Task.sleep(for: .milliseconds(ms)) }
                    log.append("end-\(index)")
                    active -= 1
                }
            }

            await work.finish()
            let expected = delays.indices.flatMap { ["start-\($0)", "end-\($0)"] }
            #expect(!overlapped, "case \(iteration) overlapped")
            #expect(log == expected, "case \(iteration) out of order")
        }
    }
}
