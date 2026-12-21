import SwiftUI
import UserNotifications
import UIKit
import Combine

@main
struct DaymarkApp: App {
    var body: some Scene {
        WindowGroup { ContentView() }
    }
}

// Use the local civil date for both the countdown and the message.
// A fixed calendar anchor keeps the rotation independent of notification refreshes.
private enum DaymarkDate {
    static var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .current
        return calendar
    }

    static func key(_ date: Date) -> String {
        let c = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", c.year!, c.month!, c.day!)
    }

    static func parse(_ key: String) -> Date? {
        let fields = key.split(separator: "-").map { Int($0) }
        guard fields.count == 3, let year = fields[0], let month = fields[1], let day = fields[2] else { return nil }
        return calendar.date(from: DateComponents(year: year, month: month, day: day))
    }

    static func days(from start: Date, to end: Date) -> Int {
        let cal = calendar
        return cal.dateComponents([.day], from: cal.startOfDay(for: start), to: cal.startOfDay(for: end)).day ?? 0
    }

    static func index(for date: Date, count: Int) -> Int {
        let day = calendar.ordinality(of: .day, in: .era, for: date) ?? 1
        return (day - 1) % count
    }
}

private enum Encouragement {
    static let messages = [
        // 1–10
        "Picture your first Monday with nowhere you have to be.",
        "Give yourself credit for how far you’ve come.",
        "What would you do with a whole afternoon to yourself?",
        "Every ordinary workday helped you get this far.",
        "Make a little room today for something you love.",
        "Somewhere ahead is a morning without an alarm.",
        "Your steady effort is starting to add up.",
        "Think of someone you’d like to see more often. Give them a call.",
        "Even a slow day brings retirement one day closer.",
        "Which hobby deserves a comeback?",
        // 11–20
        "You’ve learned things that made someone else’s job easier.",
        "Save a spot on your calendar for a little adventure.",
        "One day you’ll take the scenic route just because you can.",
        "A hard day still counts. Be kind to yourself.",
        "What’s the first place you’d visit on a quiet weekday?",
        "You’ve earned a moment to sit back and feel proud.",
        "Try a small piece of your retirement plans this week.",
        "Here’s to long lunches with old friends.",
        "Remember your first day at work? Look how far you’ve come.",
        "The book you’ve been saving is worth starting today.",
        // 21–30
        "Your calendar is getting closer to being yours.",
        "Celebrate one small win before the day is over.",
        "Imagine taking your morning coffee somewhere with a view.",
        "All those early starts have brought you here.",
        "Pick a skill you’d love to learn just for fun.",
        "You’re closer today than you were yesterday.",
        "Your next chapter has room for a few surprises.",
        "Take a walk today at the pace you’d choose in retirement.",
        "Think of one person whose day you made better at work.",
        "Someday a Tuesday can feel like a Saturday.",
        // 31–40
        "Start a list of things you’d happily lose track of time doing.",
        "Let yourself enjoy the progress you’ve made.",
        "A favorite song and a quiet morning can be a plan.",
        "Your experience is something you get to take with you.",
        "Who would you invite to your first retirement breakfast?",
        "Today is part of the life you’ve worked for. Enjoy a bit of it.",
        "You’ve made it through busy seasons before. Keep going.",
        "Give an old dream another look. It might still fit.",
        "Think of the stories you’ll tell after your last day at work.",
        "Leave a little space in your plans for doing absolutely nothing.",
        // 41–50
        "Some of your best firsts are still ahead.",
        "Pick a weekday tradition you’d like to start.",
        "Look back a year. What are you proud of?",
        "You’re getting closer to choosing how your mornings begin.",
        "Make time for someone who makes you laugh.",
        "Think of a place nearby you’ve always meant to explore.",
        "You’ve put in the hours. Take a moment to appreciate them.",
        "Imagine saying yes to plans without checking your work schedule.",
        "Bring one thing you’re looking forward to into today.",
        "One more day behind you. Take a breath and smile.",
    ]

    static func line(for day: Date, remaining: Int) -> String {
        if remaining < 0 { return "Enjoy this time you’ve worked so hard for." }
        if remaining == 0 { return "You made it! Enjoy your first day of retirement." }
        return messages[DaymarkDate.index(for: day, count: messages.count)]
    }

    static func notification(on day: Date, remaining: Int, name: String) -> String {
        let greeting = name.isEmpty ? "" : ", \(name)"
        let prefix = remaining == 0 ? "Happy retirement\(greeting)!" :
            "\(remaining.formatted()) more \(remaining == 1 ? "day" : "days")\(greeting)."
        return prefix + " " + line(for: day, remaining: remaining)
    }
}

private struct ReminderPlan: Equatable {
    let target: String
    let name: String
    let hour: Int
    let minute: Int
}

@MainActor
private final class Reminders: ObservableObject {
    @Published private(set) var allowed = false
    @Published private(set) var problem: String?
    private var update: Task<Void, Never>?
    private let window = 60

    // Serialize edits so a slower, older request cannot overwrite a newer plan.
    func refresh(_ plan: ReminderPlan) {
        let previous = update
        previous?.cancel()
        update = Task { [weak self] in
            await previous?.value
            guard let self, !Task.isCancelled else { return }
            await self.schedule(plan)
        }
    }

    private func schedule(_ plan: ReminderPlan) async {
        let center = UNUserNotificationCenter.current()
        let settings = await center.notificationSettings()
        guard !Task.isCancelled else { return }
        allowed = settings.authorizationStatus == .authorized || settings.authorizationStatus == .provisional
        problem = nil
        let identifiers = (0..<window).map { "daymark-\($0)" }
        guard allowed, let target = DaymarkDate.parse(plan.target) else {
            center.removePendingNotificationRequests(withIdentifiers: identifiers)
            return
        }

        let now = Date()
        let cal = DaymarkDate.calendar
        let today = cal.startOfDay(for: now)
        let pending = await center.pendingNotificationRequests()
        guard !Task.isCancelled else { return }
        var unused = Set(identifiers)
        var failure = false
        var slots = 0

        // Each day occupies one of the original 60 request IDs, including
        // after an upgrade. Replacing in place avoids clearing the entire queue.
        for offset in 0...window {
            guard !Task.isCancelled else { return }
            guard let day = cal.date(byAdding: .day, value: offset, to: today), day <= target else { break }
            guard let fire = cal.date(bySettingHour: plan.hour, minute: plan.minute, second: 0, of: day),
                  cal.isDate(fire, inSameDayAs: day), fire > now else { continue }

            let remaining = DaymarkDate.days(from: day, to: target)
            let id = identifiers[DaymarkDate.index(for: day, count: window)]
            let body = Encouragement.notification(on: day, remaining: remaining, name: plan.name)
            let title = remaining == 0 ? "It’s retirement day!" : "Your retirement countdown"
            unused.remove(id)
            var parts = cal.dateComponents([.year, .month, .day, .hour, .minute], from: fire)
            parts.calendar = Calendar(identifier: .gregorian)
            let existing = pending.first { $0.identifier == id }
            if existing?.content.body != body || existing?.content.title != title ||
                (existing?.trigger as? UNCalendarNotificationTrigger)?.nextTriggerDate() != fire {
                let content = UNMutableNotificationContent()
                content.title = title
                content.body = body
                content.sound = .default
                let trigger = UNCalendarNotificationTrigger(dateMatching: parts, repeats: false)
                do {
                    try await center.add(UNNotificationRequest(identifier: id, content: content, trigger: trigger))
                } catch {
                    failure = true
                    unused.insert(id)
                }
            }
            slots += 1
            if slots == window { break }
        }
        guard !Task.isCancelled else { return }
        if !unused.isEmpty { center.removePendingNotificationRequests(withIdentifiers: Array(unused)) }
        if failure { problem = "Some reminders couldn’t be saved. Open Daymark again to retry." }
    }
}

@MainActor
struct ContentView: View {
    @AppStorage("retirementDate") private var retirementDate = "2029-10-08"
    @AppStorage("displayName") private var displayName = ""
    @AppStorage("reminderHour") private var reminderHour = 8
    @AppStorage("reminderMinute") private var reminderMinute = 0
    @AppStorage("didFinishSetup") private var didFinishSetup = false
    @State private var selectedTab = 0
    @Environment(\.scenePhase) private var scenePhase
    @StateObject private var reminders = Reminders()
    @State private var today = DaymarkDate.calendar.startOfDay(for: Date())
    @State private var askingPermission = false
    @State private var notificationMessage: String?
    @State private var setupByAge = false
    @State private var setupRetirementAge = 65
    @State private var setupBirthDate = Calendar.current.date(from: DateComponents(year: 1985, month: 1, day: 1)) ?? Date()

    private let green = Color(red: 0.14, green: 0.42, blue: 0.30)
    private let cream = Color(red: 0.96, green: 0.96, blue: 0.93)

    private var targetDate: Date { DaymarkDate.parse(retirementDate) ?? today }
    private var remaining: Int { DaymarkDate.days(from: today, to: targetDate) }
    private var daysLeft: Int { max(0, remaining) }
    private var timeLeft: String {
        let parts = DaymarkDate.calendar.dateComponents([.year, .month, .day], from: today, to: max(today, targetDate))
        let years = parts.year ?? 0
        let months = parts.month ?? 0
        if years == 0 && months == 0 { return "\(daysLeft) \(daysLeft == 1 ? "day" : "days")" }
        return "\(years)y \(months)m"
    }
    private var plan: ReminderPlan {
        ReminderPlan(target: retirementDate, name: displayName.trimmingCharacters(in: .whitespacesAndNewlines),
                     hour: reminderHour, minute: reminderMinute)
    }
    private var minimumAge: Int {
        let cal = DaymarkDate.calendar
        let age = cal.dateComponents([.year], from: cal.startOfDay(for: setupBirthDate), to: today).year ?? 0
        return min(100, max(40, age + 1))
    }
    private func refresh() {
        today = DaymarkDate.calendar.startOfDay(for: Date())
        if didFinishSetup { reminders.refresh(plan) }
    }
    private var reminderDate: Date { Calendar.current.date(from: DateComponents(hour: reminderHour, minute: reminderMinute)) ?? Date() }

    var body: some View {
        ZStack {
            cream.ignoresSafeArea()
            if didFinishSetup {
                TabView(selection: $selectedTab) {
                    home.tag(0).tabItem { Label("Today", systemImage: "house.fill") }
                    preferences.tag(1).tabItem { Label("Settings", systemImage: "slider.horizontal.3") }
                }
                .tint(green)
            } else { setup }
            if let notificationMessage {
                VStack { Spacer(); Text(notificationMessage).font(.subheadline.weight(.semibold)).foregroundStyle(.white).padding().background(.black.opacity(0.82), in: Capsule()).padding(.bottom, 24) }
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .preferredColorScheme(.light)
        .onChange(of: scenePhase, initial: true) { _, phase in
            if phase == .active { refresh() }
        }
        .onChange(of: plan) { refresh() }
        .onChange(of: didFinishSetup) { refresh() }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.significantTimeChangeNotification)) { _ in
            refresh()
        }
    }

    private var brand: some View {
        HStack(spacing: 9) {
            Image(systemName: "arrow.up.right").font(.headline.bold()).foregroundStyle(.white).frame(width: 32, height: 32).background(green, in: RoundedRectangle(cornerRadius: 11))
            Text("daymark").font(.system(size: 20, weight: .bold, design: .rounded)).tracking(-0.6)
            Spacer()
            Text("YOUR NEXT CHAPTER").font(.system(size: 9, weight: .bold)).tracking(1).foregroundStyle(green).padding(.horizontal, 10).padding(.vertical, 8).background(green.opacity(0.09), in: Capsule())
        }
    }

    private var reminderStatus: String {
        if remaining < 0 { return "Your countdown is complete" }
        if !reminders.allowed { return "Off in iPhone Settings" }
        if reminders.problem != nil { return "Check reminder settings" }
        if remaining == 0 { return "Last reminder today" }
        return "Every day at \(reminderDate.formatted(date: .omitted, time: .shortened))"
    }

    private var home: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    brand.padding(.top, 8)
                    VStack(alignment: .leading, spacing: 6) {
                        Text(displayName.isEmpty ? "A NEW DAY FOR YOUR FUTURE" : "HELLO, \(displayName.uppercased())").font(.system(size: 10, weight: .bold)).tracking(1.4).foregroundStyle(.secondary)
                        Text(remaining > 0 ? "Your time is\ngetting closer." : "Happy retirement!").font(.system(size: 34, weight: .bold, design: .rounded)).tracking(-1.4).lineSpacing(-2)
                        Text(remaining > 0 ? "One small day at a time." : "Here’s to a new rhythm.").font(.subheadline).foregroundStyle(.secondary)
                    }
                    countdownCard
                    HStack(spacing: 12) {
                        statCard(label: "TIME LEFT", value: timeLeft, caption: remaining > 0 ? "until retirement" : "you made it")
                        statCard(label: "RETIREMENT DATE", value: targetDate.formatted(.dateTime.year()), caption: targetDate.formatted(.dateTime.month(.wide).day()))
                    }
                    Text("A gentle nudge").font(.headline).padding(.top, 3)
                    HStack(spacing: 12) {
                        Image(systemName: "bell.badge.fill").foregroundStyle(green).frame(width: 40, height: 40).background(green.opacity(0.09), in: RoundedRectangle(cornerRadius: 13))
                        VStack(alignment: .leading, spacing: 4) { Text("Your daily countdown").font(.subheadline.weight(.semibold)); Text(reminderStatus).font(.caption).foregroundStyle(.secondary) }
                        Spacer(); Image(systemName: reminders.allowed && remaining >= 0 && reminders.problem == nil ? "checkmark.circle.fill" : "bell.slash").foregroundStyle(green)
                    }.padding(14).background(.white.opacity(0.8), in: RoundedRectangle(cornerRadius: 18))
                    Text(reminders.problem ?? "Daymark schedules up to 60 reminders ahead. Open the app once a month to keep them going.").font(.caption2).foregroundStyle(.secondary).padding(.horizontal, 3)
                }.padding(.horizontal, 22).padding(.bottom, 24)
            }.toolbar(.hidden, for: .navigationBar)
        }
    }

    private var countdownCard: some View {
        VStack(alignment: .leading, spacing: 7) {
            Text("COUNTING DOWN TO YOUR RETIREMENT").font(.system(size: 9, weight: .bold)).tracking(1.1).foregroundStyle(.white.opacity(0.78))
            Text(daysLeft.formatted()).font(.system(size: 68, weight: .bold, design: .rounded)).tracking(-4).contentTransition(.numericText()).foregroundStyle(.white)
            Text(remaining <= 0 ? "days left to wait" : (daysLeft == 1 ? "day until your retirement" : "days until your retirement")).font(.subheadline).foregroundStyle(.white.opacity(0.78))
            HStack { Text("Your journey"); Spacer(); Text(targetDate.formatted(date: .abbreviated, time: .omitted)) }.font(.caption2.weight(.medium)).foregroundStyle(.white.opacity(0.78)).padding(.top, 12)
            Text(Encouragement.line(for: today, remaining: remaining)).fixedSize(horizontal: false, vertical: true).font(.subheadline.weight(.semibold)).foregroundStyle(.white).padding(.top, 5)
        }.padding(22).background(green, in: RoundedRectangle(cornerRadius: 27)).shadow(color: green.opacity(0.15), radius: 18, y: 8)
    }
    private func statCard(label: String, value: String, caption: String) -> some View {
        VStack(alignment: .leading, spacing: 8) { Text(label).font(.system(size: 9, weight: .bold)).tracking(0.8).foregroundStyle(.secondary); Text(value).font(.system(size: 21, weight: .bold, design: .rounded)).tracking(-0.5); Text(caption).font(.system(size: 10)).foregroundStyle(.secondary).lineLimit(1) }.frame(maxWidth: .infinity, alignment: .leading).padding(14).background(.white.opacity(0.8), in: RoundedRectangle(cornerRadius: 18))
    }

    private var setup: some View {
        ScrollView {
            setupForm
        }.scrollDismissesKeyboard(.interactively)
    }

    private var setupForm: some View {
        VStack(alignment: .leading, spacing: 20) {
            brand.padding(.top, 12)
            Spacer().frame(height: 10)
            Text("Make the days\nfeel a little lighter.").font(.system(size: 33, weight: .bold, design: .rounded)).tracking(-1.3)
            Text("Choose a date or the age you plan to retire. We'll help you celebrate the progress along the way.").font(.subheadline).foregroundStyle(.secondary)
            Picker("Retirement goal", selection: $setupByAge) {
                Text("A date").tag(false)
                Text("An age").tag(true)
            }.pickerStyle(.segmented)
            if setupByAge {
                VStack(alignment: .leading, spacing: 12) {
                    Text("YOUR BIRTH DATE").font(.system(size: 9, weight: .bold)).tracking(1).foregroundStyle(.secondary)
                    DatePicker("Birth date", selection: $setupBirthDate, in: (DaymarkDate.calendar.date(byAdding: .year, value: -100, to: today) ?? today)...Date(), displayedComponents: .date).labelsHidden()
                        .onChange(of: setupBirthDate) { setupRetirementAge = max(minimumAge, setupRetirementAge) }
                    Stepper("Retirement age: \(setupRetirementAge)", value: $setupRetirementAge, in: minimumAge...100)
                }.frame(maxWidth: .infinity, alignment: .leading).padding(14).background(.white.opacity(0.85), in: RoundedRectangle(cornerRadius: 15))
            } else {
                datePickerCard(title: "RETIREMENT DATE", date: Binding(get: { max(today, targetDate) }, set: { retirementDate = DaymarkDate.key($0) }))
            }
            VStack(alignment: .leading, spacing: 8) { Text("WHAT SHOULD WE CALL YOU? (OPTIONAL)").font(.system(size: 9, weight: .bold)).tracking(1).foregroundStyle(.secondary); TextField("Your name", text: $displayName).textInputAutocapitalization(.words).padding(15).background(.white.opacity(0.85), in: RoundedRectangle(cornerRadius: 15)) }
            Button {
                if setupByAge, let date = DaymarkDate.calendar.date(byAdding: .year, value: max(minimumAge, setupRetirementAge), to: setupBirthDate) {
                    retirementDate = DaymarkDate.key(date)
                }
                if !setupByAge && targetDate < today { retirementDate = DaymarkDate.key(today) }
                didFinishSetup = true
                Task { await enableNotifications(openSettingsIfDenied: false) }
            } label: { Text("Start my countdown").font(.headline).foregroundStyle(.white).frame(maxWidth: .infinity).padding(16).background(green, in: RoundedRectangle(cornerRadius: 16)) }
            Text("Daily reminders are optional and can be changed later.").font(.caption).foregroundStyle(.secondary).frame(maxWidth: .infinity)
            Spacer()
        }.padding(.horizontal, 24).padding(.bottom, 18)
    }

    private var preferences: some View {
        NavigationStack {
            Form {
                Section("YOUR COUNTDOWN") {
                    DatePicker("Retirement date", selection: Binding(get: { max(today, targetDate) }, set: { retirementDate = DaymarkDate.key($0) }), in: today..., displayedComponents: .date)
                    TextField("Your name", text: $displayName).textInputAutocapitalization(.words)
                }
                Section("DAILY REMINDER") {
                    DatePicker("Remind me at", selection: Binding(get: { reminderDate }, set: { reminderHour = Calendar.current.component(.hour, from: $0); reminderMinute = Calendar.current.component(.minute, from: $0) }), displayedComponents: .hourAndMinute)
                    if reminders.allowed {
                        Link("Manage notifications in iPhone Settings", destination: URL(string: UIApplication.openNotificationSettingsURLString)!)
                    } else {
                        Button("Turn on daily notifications") { Task { await enableNotifications() } }
                            .disabled(askingPermission)
                    }
                }
                Section { Text("Each day brings a different message. The 50 messages repeat in order. Open Daymark monthly to keep the next 60 reminders scheduled.").font(.footnote).foregroundStyle(.secondary) }
                Section {
                    NavigationLink("Privacy Policy") { PrivacyPolicyView() }
                    Link("Contact support", destination: URL(string: "mailto:contact@samuelwebster.tech")!)
                }
                Section { Button("Edit setup") { didFinishSetup = false }.foregroundStyle(green) }
            }.scrollContentBackground(.hidden).background(cream).navigationTitle("Your countdown")
        }
    }
    private func datePickerCard(title: String, date: Binding<Date>) -> some View {
        VStack(alignment: .leading, spacing: 8) { Text(title).font(.system(size: 9, weight: .bold)).tracking(1).foregroundStyle(.secondary); DatePicker("", selection: date, in: today..., displayedComponents: .date).labelsHidden().datePickerStyle(.compact) }.frame(maxWidth: .infinity, alignment: .leading).padding(14).background(.white.opacity(0.85), in: RoundedRectangle(cornerRadius: 15))
    }
    @MainActor
    private func enableNotifications(openSettingsIfDenied: Bool = true) async {
        guard !askingPermission else { return }
        askingPermission = true
        defer { askingPermission = false }
        let center = UNUserNotificationCenter.current()
        if await center.notificationSettings().authorizationStatus == .denied {
            if openSettingsIfDenied, let url = URL(string: UIApplication.openNotificationSettingsURLString) {
                _ = await UIApplication.shared.open(url)
            }
            return
        }
        do {
            let granted = try await center.requestAuthorization(options: [.alert, .sound])
            refresh()
            showMessage(granted ? "Daily reminders are on" : "Reminders are off")
        } catch { showMessage("Couldn’t enable reminders") }
    }
    private func showMessage(_ text: String) { withAnimation { notificationMessage = text }; DispatchQueue.main.asyncAfter(deadline: .now() + 2.4) { withAnimation { notificationMessage = nil } } }
}

private struct PrivacyPolicyView: View {
    var body: some View {
        List {
            Section("Your countdown") {
                Text("Daymark saves your optional name, retirement date, setup status and reminder time on your iPhone. Your birth date is used to calculate your retirement date and is not saved by Daymark.")
            }
            Section("Notifications") {
                Text("Your iPhone schedules reminders locally. A preview may show your name and the number of days left. Change notification permissions or previews in iPhone Settings.")
            }
            Section("Your choices") {
                Text("Daymark has no accounts, tracking, ads or third-party analytics. The app does not send your countdown information to us or anyone else. Edit your settings in Daymark or delete the app to remove its local data.")
            }
            Section("Support") {
                Text("If you choose to email support, we use your email address and the details you send to respond to your request. Contact us to request deletion of support correspondence.")
                Link("contact@samuelwebster.tech", destination: URL(string: "mailto:contact@samuelwebster.tech")!)
            }
        }
        .navigationTitle("Privacy Policy")
        .navigationBarTitleDisplayMode(.inline)
    }
}
