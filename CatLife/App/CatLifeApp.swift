import SwiftUI

@main
struct CatLifeApp: App {
    @State private var store: DiaryAppStore = {
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-uiTestMultiRoom") {
            return DiaryAppStore.makeUITestMultiRoomStore()
        }
        #endif
        return DiaryAppStore()
    }()

    var body: some Scene {
        WindowGroup {
            DiaryRootView(store: store)
        }
    }
}
