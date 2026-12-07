//
// Szkolny iOS — nieoficjalny port aplikacji Szkolny.eu (https://github.com/szkolny-eu/szkolny-android)
// Copyright (C) autorzy Szkolny.eu oraz autorzy portu
//
// Ten program jest wolnym oprogramowaniem: możesz go rozprowadzać dalej i/lub modyfikować
// na warunkach Powszechnej Licencji Publicznej GNU w wersji 3 (GPLv3). Patrz plik LICENSE.
//

import SwiftUI
import UserNotifications
import SzkolnyEdziennik

final class AppDelegate: NSObject, UIApplicationDelegate, UNUserNotificationCenterDelegate {
    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        UNUserNotificationCenter.current().delegate = self
        BackgroundSync.register()
        return true
    }

    // pokazuj powiadomienia także, gdy aplikacja jest na pierwszym planie
    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                                withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        completionHandler([.banner, .list, .sound])
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
                                withCompletionHandler completionHandler: @escaping () -> Void) {
        let info = response.notification.request.content.userInfo
        if let profileId = info["profileId"] as? Int, let type = info["type"] as? Int {
            NotificationCenter.default.post(name: .openFromNotification, object: nil,
                                            userInfo: ["profileId": profileId, "type": type])
        }
        completionHandler()
    }
}

extension Notification.Name {
    static let openFromNotification = Notification.Name("szkolny.openFromNotification")
}

@main
struct SzkolnyApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) var delegate
    @StateObject private var app = AppState()
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage("appTheme") private var theme = 0

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(app)
                .preferredColorScheme(theme == 1 ? .light : theme == 2 ? .dark : nil)
        }
        .onChange(of: scenePhase) { phase in
            switch phase {
            case .active:
                // dane mogły się zmienić podczas synchronizacji w tle
                app.reload()
            case .background:
                BackgroundSync.schedule()
            default:
                break
            }
        }
    }
}
