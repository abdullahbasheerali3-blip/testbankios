import Foundation
import Combine

// Port of Android data/LocalBank.kt (NotificationStore): the in-app notification inbox.

struct AppNotification: Codable, Hashable, Identifiable {
    var id: String
    var at: String
    var type: String // payment | card | security | account
    var title: String
    var body: String
    var read: Bool = false
}

extension AppNotification {
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            id: c.v(.id, ""),
            at: c.v(.at, ""),
            type: c.v(.type, "account"),
            title: c.v(.title, ""),
            body: c.v(.body, ""),
            read: c.v(.read, false)
        )
    }
}

/// In-app notification inbox, stored on the device. Observe `version` (or the object) from SwiftUI.
final class NotificationStore: ObservableObject {
    private static let key = "inbox_local.items"
    private static let maxItems = 100
    private let lock = NSLock()

    /// Bumped on every change so SwiftUI screens refresh.
    @Published private(set) var version: Int = 0

    func list() -> [AppNotification] {
        lock.lock(); defer { lock.unlock() }
        return LocalJSON.load([AppNotification].self, key: NotificationStore.key) ?? []
    }

    private func save(_ items: [AppNotification]) {
        lock.lock()
        LocalJSON.save(Array(items.prefix(NotificationStore.maxItems)), key: NotificationStore.key)
        lock.unlock()
        if Thread.isMainThread {
            version += 1
        } else {
            DispatchQueue.main.async { self.version += 1 }
        }
    }

    func add(type: String, title: String, body: String) {
        let n = AppNotification(id: "n_\(TimeKit.nanoTime())", at: TimeKit.nowInstant(), type: type, title: title, body: body, read: false)
        save([n] + list())
    }

    func unreadCount() -> Int { list().filter { !$0.read }.count }

    func markRead(id: String) {
        save(list().map { item -> AppNotification in
            var n = item
            if n.id == id { n.read = true }
            return n
        })
    }

    func markAllRead() {
        save(list().map { item -> AppNotification in
            var n = item
            n.read = true
            return n
        })
    }

    func clear() { save([]) }
}

/// Android `addInbox(type, title, body)`: record an entry in the in-app inbox from anywhere.
func addInbox(_ type: String, _ title: String, _ body: String) {
    Services.shared.notifications.add(type: type, title: title, body: body)
}
