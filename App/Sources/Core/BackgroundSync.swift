//
// Szkolny iOS — port aplikacji Szkolny.eu
// Licencja: GNU GPLv3
//

import Foundation
import BackgroundTasks
import UserNotifications
import SzkolnyEdziennik

/// Automatyczna synchronizacja w tle (odpowiednik `SyncWorker` z Androida).
enum BackgroundSync {
    static let taskIdentifier = "io.github.joxan2137.szkolny.sync"

    static var isEnabled: Bool {
        UserDefaults.standard.object(forKey: "backgroundSyncEnabled") as? Bool ?? true
    }

    /// Minimalny odstęp między synchronizacjami (minuty). iOS i tak decyduje o faktycznym czasie.
    static var intervalMinutes: Int {
        let v = UserDefaults.standard.integer(forKey: "syncIntervalMinutes")
        return v > 0 ? v : 60
    }

    static func register() {
        BGTaskScheduler.shared.register(forTaskWithIdentifier: taskIdentifier, using: nil) { task in
            guard let task = task as? BGAppRefreshTask else {
                task.setTaskCompleted(success: false)
                return
            }
            handle(task)
        }
    }

    static func schedule() {
        BGTaskScheduler.shared.cancel(taskRequestWithIdentifier: taskIdentifier)
        guard isEnabled else { return }
        let request = BGAppRefreshTaskRequest(identifier: taskIdentifier)
        request.earliestBeginDate = Date(timeIntervalSinceNow: TimeInterval(intervalMinutes * 60))
        try? BGTaskScheduler.shared.submit(request)
    }

    private static func handle(_ task: BGAppRefreshTask) {
        schedule()
        if isQuietHours() {
            task.setTaskCompleted(success: true)
            return
        }
        let work = Task {
            let results = await Services.sync.syncAll()
            let multiple = Services.store.profiles().count > 1
            for case .success(let r) in results {
                NotificationService.post(r.notifications, multipleProfiles: multiple)
            }
            task.setTaskCompleted(success: !results.contains { if case .failure = $0 { return true } else { return false } })
        }
        task.expirationHandler = { work.cancel() }
    }

    /// Cisza nocna — bez synchronizacji (i powiadomień) w nocy, jeśli włączona.
    static func isQuietHours() -> Bool {
        guard UserDefaults.standard.bool(forKey: "quietHoursEnabled") else { return false }
        let start = UserDefaults.standard.object(forKey: "quietHoursStart") as? Int ?? 22
        let end = UserDefaults.standard.object(forKey: "quietHoursEnd") as? Int ?? 6
        let hour = Calendar.current.component(.hour, from: Date())
        return start > end ? (hour >= start || hour < end) : (hour >= start && hour < end)
    }
}

/// Lokalne powiadomienia o nowych danych.
enum NotificationService {
    static var isEnabled: Bool {
        UserDefaults.standard.object(forKey: "notificationsEnabled") as? Bool ?? true
    }

    @discardableResult
    static func requestAuthorization() async -> Bool {
        (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .badge, .sound])) ?? false
    }

    static func post(_ notifications: [AppNotification], multipleProfiles: Bool) {
        guard isEnabled, !notifications.isEmpty else { return }
        let center = UNUserNotificationCenter.current()
        for n in notifications {
            let content = UNMutableNotificationContent()
            content.title = n.title
            content.body = n.text
            if multipleProfiles { content.subtitle = n.profileName }
            content.threadIdentifier = "\(n.profileId)-\(n.type.rawValue)"
            content.sound = BackgroundSync.isQuietHours() ? nil : .default
            content.userInfo = ["profileId": n.profileId, "type": n.type.rawValue, "thingId": n.thingId ?? 0]
            let request = UNNotificationRequest(identifier: n.id, content: content, trigger: nil)
            center.add(request)
        }
    }
}
