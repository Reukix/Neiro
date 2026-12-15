import SwiftUI
import WidgetKit

@main
struct NeiroWidgetsBundle: WidgetBundle {
    var body: some Widget {
        NeiroLiveActivityWidget()
        NeiroQuickLaunchWidget()
        NeiroPlayPauseControlWidget()
        NeiroOpenAppControlWidget()
    }
}
