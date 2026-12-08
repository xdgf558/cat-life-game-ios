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
        let store: DiaryAppStore = if args.contains("-uiTestFreshTutorial") {
            DiaryAppStore.makeUITestFreshTutorialStore(english: uiTestLanguage == .english)
        } else if args.contains("-uiTestSmallScreenStress") {
            DiaryAppStore.makeUITestSmallScreenStressStore()
        } else if args.contains("-uiTestLoft") {
            DiaryAppStore.makeUITestLoftStore(language: uiTestLanguage)
        } else if args.contains("-uiTestMultiRoom") {
            DiaryAppStore.makeUITestMultiRoomStore(language: uiTestLanguage)
        } else {
            DiaryAppStore()
        }
        if let idx = args.firstIndex(of: "-uiTestVisitURL"), idx + 1 < args.count,
           let visitURL = URL(string: args[idx + 1]) {
            store.handleIncomingURL(visitURL)
        }
        return store
        #else
        return DiaryAppStore()
        #endif
    }()

    var body: some Scene {
        WindowGroup {
            DiaryRootView(store: store)
        }
    }
}
