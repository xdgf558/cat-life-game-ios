import SwiftUI

@main
struct CatLifeApp: App {
    @State private var store: DiaryAppStore = {
        #if DEBUG
        let args = ProcessInfo.processInfo.arguments
        if args.contains("-uiTestFreshTutorial") {
            return DiaryAppStore.makeUITestFreshTutorialStore(english: args.contains("-uiTestEnglish"))
        }
        if args.contains("-uiTestSmallScreenStress") {
            return DiaryAppStore.makeUITestSmallScreenStressStore()
        }
        if args.contains("-uiTestMultiRoom") {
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
