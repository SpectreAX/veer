import CoreGraphics
import Testing
@testable import VeerUI

struct GlassSwitchTests {
    private let iconFrames = [
        CGRect(x: 0, y: 0, width: 44, height: 32),
        CGRect(x: 44, y: 0, width: 44, height: 32),
        CGRect(x: 88, y: 0, width: 44, height: 32),
    ]

    private let textFrames = [
        CGRect(x: 0, y: 0, width: 52, height: 32),
        CGRect(x: 52, y: 0, width: 68, height: 32),
        CGRect(x: 120, y: 0, width: 56, height: 32),
    ]

    @Test func emptyFramesReturnNilCenterAndIndex() {
        #expect(GlassSwitchLayout.clampedCenterX(for: 20, in: []) == nil)
        #expect(GlassSwitchLayout.nearestIndex(for: 20, in: []) == nil)
        #expect(GlassSwitchLayout.lensWidth(at: 0, in: [], expanded: true) == 44)
    }

    @Test func clampsCenterXWithinOuterSegmentCenters() {
        #expect(GlassSwitchLayout.clampedCenterX(for: -30, in: iconFrames) == 22)
        #expect(GlassSwitchLayout.clampedCenterX(for: 200, in: iconFrames) == 110)
        #expect(GlassSwitchLayout.clampedCenterX(for: 60, in: iconFrames) == 60)
    }

    @Test func nearestIndexSnapsAcrossEqualAndUnequalSegments() {
        #expect(GlassSwitchLayout.nearestIndex(for: 22, in: iconFrames) == 0)
        #expect(GlassSwitchLayout.nearestIndex(for: 45, in: iconFrames) == 1)
        #expect(GlassSwitchLayout.nearestIndex(for: 105, in: iconFrames) == 2)

        #expect(GlassSwitchLayout.nearestIndex(for: 50, in: textFrames) == 0)
        #expect(GlassSwitchLayout.nearestIndex(for: 60, in: textFrames) == 1)
        #expect(GlassSwitchLayout.nearestIndex(for: 145, in: textFrames) == 2)
    }

    @Test func lensWidthExpandsOnlyWhenNotReducedMotion() {
        #expect(GlassSwitchLayout.lensWidth(at: 1, in: textFrames, expanded: true) == 74)
        #expect(GlassSwitchLayout.lensWidth(at: 1, in: textFrames, expanded: false) == 68)
        #expect(GlassSwitchLayout.lensWidth(at: 9, in: textFrames, expanded: true) == 44)
    }
}
