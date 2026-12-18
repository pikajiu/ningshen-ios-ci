import Foundation
import UserNotifications

enum FocusNotification {
    static let focusCompleteIdentifier = "focus-session-complete"
    @MainActor private static var pendingScheduleTask: Task<Void, Never>?

    @MainActor static func scheduleFocusComplete(after seconds: TimeInterval) {
        pendingScheduleTask?.cancel()
        pendingScheduleTask = nil
        let interval = max(1, seconds)
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: [focusCompleteIdentifier])
        pendingScheduleTask = Task {
            let settings = await center.notificationSettings()
            guard !Task.isCancelled else { return }
            let allowed: Bool
            switch settings.authorizationStatus {
            case .authorized, .provisional, .ephemeral:
                allowed = true
            case .notDetermined:
                allowed = (try? await center.requestAuthorization(options: [.alert, .sound])) ?? false
                guard !Task.isCancelled else { return }
            case .denied:
                allowed = false
            @unknown default:
                allowed = false
            }
            guard !Task.isCancelled, allowed else { return }
            let content = UNMutableNotificationContent()
            content.title = "凝神"
            content.body = "本次专注已完成，回来和阿凝结算吧"
            content.sound = .default
            let trigger = UNTimeIntervalNotificationTrigger(timeInterval: interval, repeats: false)
            let request = UNNotificationRequest(identifier: focusCompleteIdentifier, content: content, trigger: trigger)
            guard !Task.isCancelled else { return }
            try? await center.add(request)
        }
    }

    @MainActor static func cancelFocusComplete() {
        pendingScheduleTask?.cancel()
        pendingScheduleTask = nil
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: [focusCompleteIdentifier])
        center.removeDeliveredNotifications(withIdentifiers: [focusCompleteIdentifier])
    }
}
