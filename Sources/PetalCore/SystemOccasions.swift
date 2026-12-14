import Foundation
import EventKit
import Contacts

public struct SystemOccasions: OccasionProvider {
    public init() {}

    public static func requestAccess() async {
        let store = EKEventStore()
        _ = try? await store.requestFullAccessToEvents()
        _ = try? await CNContactStore().requestAccess(for: .contacts)
    }

    public func occasions(on day: Date) async -> [Occasion] {
        var out: [Occasion] = []
        let cal = Calendar.current
        let start = cal.startOfDay(for: day)
        let end = cal.date(byAdding: .day, value: 1, to: start) ?? start
        if EKEventStore.authorizationStatus(for: .event) == .fullAccess {
            let store = EKEventStore()
            let predicate = store.predicateForEvents(withStart: start, end: end, calendars: nil)
            for event in store.events(matching: predicate) {
                out.append(Occasion(title: event.title ?? "", start: event.startDate, allDay: event.isAllDay))
            }
        }
        if CNContactStore.authorizationStatus(for: .contacts) == .authorized {
            let store = CNContactStore()
            let keys = [CNContactGivenNameKey, CNContactBirthdayKey] as [CNKeyDescriptor]
            let request = CNContactFetchRequest(keysToFetch: keys)
            let target = cal.dateComponents([.month, .day], from: day)
            try? store.enumerateContacts(with: request) { contact, _ in
                if let b = contact.birthday, b.month == target.month, b.day == target.day, !contact.givenName.isEmpty {
                    out.append(Occasion(title: "\(contact.givenName)’s birthday", start: start, allDay: true))
                }
            }
        }
        return out
    }
}
