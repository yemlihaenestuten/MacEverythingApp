import SwiftUI

@main
struct MyApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var delegate

    init() {
        FanCLI.runIfRequested()
    }

    var body: some Scene { Settings { EmptyView() } }
}
