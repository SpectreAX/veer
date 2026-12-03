import AppKit
import SwiftUI
import Testing
@testable import VeerUI

/// Tokens that replaced arithmetic or moved to the shared appearance helper keep the values they
/// had, so the change draws the same pixels. Increase Contrast cannot be checked here:
/// `NSAppearance(named:)` hands back the plain appearance for those names.
@MainActor struct TokenTests {
    private func components(_ color: Color, in name: NSAppearance.Name) throws -> [CGFloat] {
        let appearance = try #require(NSAppearance(named: name))
        var resolved: NSColor?
        appearance.performAsCurrentDrawingAppearance {
            resolved = NSColor(color).usingColorSpace(.sRGB)
        }
        let color = try #require(resolved)
        return [color.redComponent, color.greenComponent, color.blueComponent, color.alphaComponent]
    }

    private func close(_ first: [CGFloat], _ second: [CGFloat]) -> Bool {
        zip(first, second).allSatisfy { abs($0 - $1) < 0.0005 }
    }

    @Test func radiiThatReplacedArithmetic() {
        #expect(Radius.xxlarge == 24) // was Radius.large * 1.5
        #expect(Radius.xlarge == 20) // was Radius.large + Spacing.xs
        #expect(Radius.tiny == 4) // was Radius.small - 2
        #expect([Radius.tiny, Radius.small, Radius.medium, Radius.large, Radius.xlarge, Radius.xxlarge] == [4, 6, 10, 16, 20, 24])
    }

    @Test func theUserBubbleKeepsItsLightAndDarkColors() throws {
        #expect(close(try components(.userBubble, in: .aqua), [0.88, 0.95, 0.90, 1]))
        #expect(close(try components(.userBubble, in: .darkAqua), [0.16, 0.27, 0.20, 1]))
    }

    @Test func chartSlotsFollowLightAndDark() throws {
        for index in ChartPalette.slots.indices {
            let slot = ChartPalette.slots[index]
            for (name, hex) in [(NSAppearance.Name.aqua, slot.light), (.darkAqua, slot.dark)] {
                let expected = [CGFloat((hex >> 16) & 0xff) / 255, CGFloat((hex >> 8) & 0xff) / 255, CGFloat(hex & 0xff) / 255, 1]
                #expect(close(try components(ChartPalette.color(index), in: name), expected))
            }
        }
    }
}
