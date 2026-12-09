import AppKit
import Foundation
import SwiftUI
import Testing
@testable import VeerApp

struct SplitDetailLayoutTests {
    @MainActor @Test func sidebarLabelsDoNotImposeTheirRestingWidthOnACollapsingNativeColumn() {
        let view = NSHostingView(rootView: SidebarRevealLayout(width: 200) {
            Color.clear.frame(minWidth: 200, minHeight: 100)
        })
        #expect(view.fittingSize.width == 0)
    }

    @MainActor @Test func theViewportDoesNotAdvertiseItsCurrentWidthAsANativeMinimum() {
        let view = NSHostingView(rootView: VisibleDetailLayout(width: 860) {
            Color.clear.frame(minWidth: 640, minHeight: 100)
        })
        #expect(view.fittingSize.width < 180)
    }

    @Test func pagesStayWithinTheSplitWhileTheNativeColumnUsesItsDestinationWidth() {
        // Show, interrupt and reverse: the native proposal may still be 1080 throughout.
        let positions: [CGFloat] = [0, 4, 38, 106, 145, 127, 60, 12, 0, 44, 130, 200]
        for leading in positions {
            let width = SplitDetailLayout.visibleWidth(proposed: 1080, split: 1080, leading: leading)
            #expect(leading + width <= 1080)
            #expect(width >= 880)
        }
    }

    @Test func anAgentPanelAndAResizedSidebarUseTheSplitAreaOnly() {
        let width = SplitDetailLayout.visibleWidth(proposed: 700, split: 700, leading: 260)
        #expect(width == 440)
        #expect(width + 260 + 380 == 1080)
    }

    @Test func initialAndTransientGeometryCannotGiveANegativeOrLargerThanProposedWidth() {
        #expect(SplitDetailLayout.visibleWidth(proposed: 0, split: 1080, leading: 200) == 0)
        #expect(SplitDetailLayout.visibleWidth(proposed: 500, split: 700, leading: -10) == 500)
        #expect(SplitDetailLayout.visibleWidth(proposed: 500, split: 700, leading: 701) == 0)
        #expect(SplitDetailLayout.visibleWidth(proposed: 880, split: 1080, leading: 0) == 880)
    }

    @Test func theSidebarsMotionIsAPanelMotionForThePageSoArrangementsBlendInsteadOfSnapping() {
        #expect(SidebarMotion.motion(animating: false, hiding: true, width: 200, request: 3) == nil)
        // Hiding widens the page by the sidebar's width; showing narrows it.
        #expect(SidebarMotion.motion(animating: true, hiding: true, width: 200, request: 3) == PanelMotion(id: -3, widthChange: 200))
        #expect(SidebarMotion.motion(animating: true, hiding: false, width: 220, request: 4) == PanelMotion(id: -4, widthChange: -220))
        // The Overview cards then span both ends, so the 720 pt breakpoint is crossed by blending.
        let motion = PanelMotion(id: -4, widthChange: -200)
        let ends = OverviewView.motionWidths(pageWidth: 860, motion: motion)
        #expect(ends.lowerBound < OverviewArrangement.stackBelow - 2 * 24 && ends.upperBound > OverviewArrangement.stackBelow - 2 * 24)
    }

    /// An 860 pt window with the Agent panel open: the panel gives up part of the sidebar's room, so
    /// the page changes by less than the sidebar's width, and the page is told the change it gets.
    @Test func theSidebarsMotionBesideTheOpenPanelIsThePagesRealChange() throws {
        func page(sidebar: CGFloat) -> CGFloat {
            860 - sidebar - (AgentPanelColumn.fittedWidth(saved: 380, room: 860 - sidebar) + AgentPanelColumn.chrome)
        }
        for sidebar in [200.0, 260] {
            let narrowing = AgentPanelColumn.narrowing(saved: 380, window: 860, sidebar: sidebar)
            let show = try #require(SidebarMotion.motion(animating: true, hiding: false, width: sidebar, request: 5, panelNarrowing: narrowing))
            let hide = try #require(SidebarMotion.motion(animating: true, hiding: true, width: sidebar, request: 6, panelNarrowing: narrowing))
            #expect(show.widthChange == page(sidebar: sidebar) - page(sidebar: 0))
            #expect(hide.widthChange == page(sidebar: 0) - page(sidebar: sidebar))
            // The Overview's cards then span exactly the page's two ends, so they finish where they rest.
            #expect(OverviewView.motionWidths(pageWidth: page(sidebar: 0), motion: show)
                == (page(sidebar: sidebar) - 48)...(page(sidebar: 0) - 48))
            #expect(OverviewView.motionWidths(pageWidth: page(sidebar: sidebar), motion: hide)
                == (page(sidebar: sidebar) - 48)...(page(sidebar: 0) - 48))
        }
        // 860 - 200 leaves the panel 16 pt narrower; beside the widest sidebar, 60 pt.
        #expect(AgentPanelColumn.narrowing(saved: 380, window: 860, sidebar: 200) == 16)
        #expect(AgentPanelColumn.narrowing(saved: 380, window: 860, sidebar: 260) == 60)
        #expect(SidebarMotion.motion(animating: true, hiding: false, width: 200, request: 5, panelNarrowing: 16)?.widthChange == -184)
        // A wide window narrows nothing: the page takes the sidebar's whole width.
        #expect(AgentPanelColumn.narrowing(saved: 380, window: 1300, sidebar: 260) == 0)
    }
}
