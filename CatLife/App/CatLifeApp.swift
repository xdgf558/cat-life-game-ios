import SwiftUI
import CatGameCore

@main
struct CatLifeApp: App {
    @State private var store: DiaryAppStore = {
        #if DEBUG
        let args = ProcessInfo.processInfo.arguments
        let uiTestLanguage: GameLanguage? = {
            if let idx = args.firstIndex(of: "-uiTestLanguage"), idx + 1 < args.count {
                return GameLanguage(rawValue: args[idx + 1])
            }
            if args.contains("-uiTestEnglish") {
                return .english
            }
            return nil
        }()
        if args.contains("-uiTestFreshTutorial") {
            return DiaryAppStore.makeUITestFreshTutorialStore(english: uiTestLanguage == .english)
        }
        if args.contains("-uiTestSmallScreenStress") {
            return DiaryAppStore.makeUITestSmallScreenStressStore()
        }
        if args.contains("-uiTestMultiRoom") {
            return DiaryAppStore.makeUITestMultiRoomStore(language: uiTestLanguage)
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
