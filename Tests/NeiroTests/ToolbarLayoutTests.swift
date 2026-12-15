import CoreGraphics
import Testing
@testable import Neiro

@MainActor
struct ToolbarLayoutTests {
    @Test func compactToolbarAtMinimumWindowWidth() {
        let windowWidth: CGFloat = 980
        let barWidth = windowWidth - 260 - 24
        let compactFixedWidth: CGFloat = 434

        #expect(barWidth < TopBar.compactThreshold)
        #expect(barWidth - compactFixedWidth >= 240)
    }

    @Test func fullToolbarAtCompactThreshold() {
        let fullFixedWidth: CGFloat = 530

        #expect(TopBar.compactThreshold - fullFixedWidth >= 240)
    }

    @Test func hiddenSidebarExpandsToolbarToFullMode() {
        let windowWidth: CGFloat = 980
        let barWidth = windowWidth - 16 - 16 - TopBar.hiddenSidebarLeadingInset

        #expect(16 + TopBar.hiddenSidebarLeadingInset == 150)
        #expect(barWidth >= TopBar.compactThreshold)
    }
}
