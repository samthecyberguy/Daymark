import SwiftUI
import UserNotifications

@main
struct DaymarkApp: App {
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage("retirementDate") private var retirementDate = "2029-10-08"
    @AppStorage("displayName") private var displayName = ""
    @AppStorage("reminderHour") private var reminderHour = 8
    @AppStorage("reminderMinute") private var reminderMinute = 0

    var body: some Scene {
        WindowGroup {
            ContentView()
                .task { await refreshNotifications() }
                .onChange(of: scenePhase) { _, phase in
                    if phase == .active { Task { await refreshNotifications() } }
                }
        }
    }

    private func refreshNotifications() async {
        let center = UNUserNotificationCenter.current()
        let settings = await center.notificationSettings()
        guard settings.authorizationStatus == .authorized || settings.authorizationStatus == .provisional else { return }
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd"
        guard let target = formatter.date(from: retirementDate) else { return }
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: Date())
        let days = max(0, calendar.dateComponents([.day], from: today, to: target).day ?? 0)

        center.removePendingNotificationRequests(withIdentifiers: (0..<60).map { "daymark-\($0)" })
        for offset in 0..<min(days + 1, 60) {
            guard let day = calendar.date(byAdding: .day, value: offset, to: today),
                  let fireDate = calendar.date(bySettingHour: reminderHour, minute: reminderMinute, second: 0, of: day),
                  fireDate > Date() else { continue }
            let remaining = max(0, days - offset)
            let content = UNMutableNotificationContent()
            content.title = "Your retirement countdown"
            content.body = displayName.isEmpty ? "\(remaining) more \(remaining == 1 ? "day" : "days"). You are almost there." : "\(remaining) more \(remaining == 1 ? "day" : "days"), \(displayName). You are almost there."
            content.sound = .default
            let components = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: fireDate)
            let request = UNNotificationRequest(identifier: "daymark-\(offset)", content: content, trigger: UNCalendarNotificationTrigger(dateMatching: components, repeats: false))
            try? await center.add(request)
        }
    }
}

struct ContentView: View {
    @AppStorage("retirementDate") private var retirementDate = "2029-10-08"
    @AppStorage("displayName") private var displayName = ""
    @AppStorage("reminderHour") private var reminderHour = 8
    @AppStorage("reminderMinute") private var reminderMinute = 0
    @AppStorage("didFinishSetup") private var didFinishSetup = false
    @State private var selectedTab = 0
    @State private var showSettings = false
    @State private var notificationMessage: String?
    @State private var setupByAge = false
    @State private var setupRetirementAge = 65
    @State private var setupBirthDate = Calendar.current.date(from: DateComponents(year: 1985, month: 1, day: 1)) ?? Date()

    private let green = Color(red: 0.14, green: 0.42, blue: 0.30)
    private let cream = Color(red: 0.96, green: 0.96, blue: 0.93)

    private var targetDate: Date {
        let formatter = DateFormatter(); formatter.dateFormat = "yyyy-MM-dd"
        return formatter.date(from: retirementDate) ?? Calendar.current.date(byAdding: .year, value: 3, to: Date())!
    }
    private var daysLeft: Int { max(0, Calendar.current.dateComponents([.day], from: Calendar.current.startOfDay(for: Date()), to: targetDate).day ?? 0) }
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
    }

    private var brand: some View {
        HStack(spacing: 9) {
            Image(systemName: "arrow.up.right").font(.headline.bold()).foregroundStyle(.white).frame(width: 32, height: 32).background(green, in: RoundedRectangle(cornerRadius: 11))
            Text("daymark").font(.system(size: 20, weight: .bold, design: .rounded)).tracking(-0.6)
            Spacer()
            Text("YOUR NEXT CHAPTER").font(.system(size: 9, weight: .bold)).tracking(1).foregroundStyle(green).padding(.horizontal, 10).padding(.vertical, 8).background(green.opacity(0.09), in: Capsule())
        }
    }

    private var home: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    brand.padding(.top, 8)
                    VStack(alignment: .leading, spacing: 6) {
                        Text(displayName.isEmpty ? "A NEW DAY FOR YOUR FUTURE" : "GOOD MORNING, \(displayName.uppercased())").font(.system(size: 10, weight: .bold)).tracking(1.4).foregroundStyle(.secondary)
                        Text("Your time is\ngetting closer.").font(.system(size: 34, weight: .bold, design: .rounded)).tracking(-1.4).lineSpacing(-2)
                        Text("One small day at a time.").font(.subheadline).foregroundStyle(.secondary)
                    }
                    countdownCard
                    HStack(spacing: 12) {
                        statCard(label: "TIME LEFT", value: "\(daysLeft / 365)y \((daysLeft % 365) / 30)m", caption: "until your new beginning")
                        statCard(label: "RETIREMENT DATE", value: targetDate.formatted(.dateTime.year()), caption: targetDate.formatted(.dateTime.month(.wide).day()))
                    }
                    Text("A gentle nudge").font(.headline).padding(.top, 3)
                    HStack(spacing: 12) {
                        Image(systemName: "bell.badge.fill").foregroundStyle(green).frame(width: 40, height: 40).background(green.opacity(0.09), in: RoundedRectangle(cornerRadius: 13))
                        VStack(alignment: .leading, spacing: 4) { Text("Your daily countdown").font(.subheadline.weight(.semibold)); Text("Every day at \(reminderDate.formatted(date: .omitted, time: .shortened))").font(.caption).foregroundStyle(.secondary) }
                        Spacer(); Image(systemName: "checkmark.circle.fill").foregroundStyle(green)
                    }.padding(14).background(.white.opacity(0.8), in: RoundedRectangle(cornerRadius: 18))
                    Text("Reminders are delivered on this device. Open Daymark occasionally to keep the countdown current.").font(.caption2).foregroundStyle(.secondary).padding(.horizontal, 3)
                }.padding(.horizontal, 22).padding(.bottom, 24)
            }.toolbar(.hidden, for: .navigationBar)
        }
    }

    private var countdownCard: some View {
        VStack(alignment: .leading, spacing: 7) {
            Text("COUNTING DOWN TO YOUR RETIREMENT").font(.system(size: 9, weight: .bold)).tracking(1.1).foregroundStyle(.white.opacity(0.78))
            Text(daysLeft.formatted()).font(.system(size: 68, weight: .bold, design: .rounded)).tracking(-4).contentTransition(.numericText()).foregroundStyle(.white)
            Text("days until your retirement").font(.subheadline).foregroundStyle(.white.opacity(0.78))
            HStack { Text("Your journey"); Spacer(); Text(targetDate.formatted(date: .abbreviated, time: .omitted)) }.font(.caption2.weight(.medium)).foregroundStyle(.white.opacity(0.78)).padding(.top, 12)
            Text(displayName.isEmpty ? "You are almost there. Keep going." : "You are almost there, \(displayName). Keep going.").font(.subheadline.weight(.semibold)).foregroundStyle(.white).padding(.top, 5)
        }.padding(22).background(green, in: RoundedRectangle(cornerRadius: 27)).shadow(color: green.opacity(0.15), radius: 18, y: 8)
    }
    private func statCard(label: String, value: String, caption: String) -> some View {
        VStack(alignment: .leading, spacing: 8) { Text(label).font(.system(size: 9, weight: .bold)).tracking(0.8).foregroundStyle(.secondary); Text(value).font(.system(size: 21, weight: .bold, design: .rounded)).tracking(-0.5); Text(caption).font(.system(size: 10)).foregroundStyle(.secondary).lineLimit(1) }.frame(maxWidth: .infinity, alignment: .leading).padding(14).background(.white.opacity(0.8), in: RoundedRectangle(cornerRadius: 18))
    }

    private var setup: some View {
        VStack(alignment: .leading, spacing: 20) {
            brand.padding(.top, 12)
            Spacer().frame(height: 10)
            Text("Make the days\nfeel a little lighter.").font(.system(size: 33, weight: .bold, design: .rounded)).tracking(-1.3)
            Text("Choose a date or the age you plan to retire. We’ll help you celebrate the progress along the way.").font(.subheadline).foregroundStyle(.secondary)
            Picker("Retirement goal", selection: $setupByAge) {
                Text("A date").tag(false)
                Text("An age").tag(true)
            }.pickerStyle(.segmented)
            if setupByAge {
                VStack(alignment: .leading, spacing: 12) {
                    Text("YOUR BIRTH DATE").font(.system(size: 9, weight: .bold)).tracking(1).foregroundStyle(.secondary)
                    DatePicker("Birth date", selection: $setupBirthDate, in: ...Date(), displayedComponents: .date).labelsHidden()
                    Stepper("Retirement age: \(setupRetirementAge)", value: $setupRetirementAge, in: max(40, Calendar.current.dateComponents([.year], from: setupBirthDate, to: Date()).year ?? 40)...100)
                }.frame(maxWidth: .infinity, alignment: .leading).padding(14).background(.white.opacity(0.85), in: RoundedRectangle(cornerRadius: 15))
            } else {
                datePickerCard(title: "RETIREMENT DATE", date: Binding(get: { targetDate }, set: { retirementDate = $0.formatted(.iso8601.year().month().day()) }))
            }
            VStack(alignment: .leading, spacing: 8) { Text("WHAT SHOULD WE CALL YOU? (OPTIONAL)").font(.system(size: 9, weight: .bold)).tracking(1).foregroundStyle(.secondary); TextField("Your name", text: $displayName).textInputAutocapitalization(.words).padding(15).background(.white.opacity(0.85), in: RoundedRectangle(cornerRadius: 15)) }
            Button {
                if setupByAge, let date = Calendar.current.date(byAdding: .year, value: setupRetirementAge, to: setupBirthDate) {
                    retirementDate = date.formatted(.iso8601.year().month().day())
                }
                Task { await enableNotifications(); didFinishSetup = true }
            } label: { Text("Start my countdown").font(.headline).foregroundStyle(.white).frame(maxWidth: .infinity).padding(16).background(green, in: RoundedRectangle(cornerRadius: 16)) }
            Text("Daily reminders are optional and can be changed later.").font(.caption).foregroundStyle(.secondary).frame(maxWidth: .infinity)
            Spacer()
        }.padding(.horizontal, 24).padding(.bottom, 18)
    }

    private var preferences: some View {
        NavigationStack {
            Form {
                Section("YOUR COUNTDOWN") {
                    DatePicker("Retirement date", selection: Binding(get: { targetDate }, set: { retirementDate = $0.formatted(.iso8601.year().month().day()); scheduleAgain() }), in: Date()..., displayedComponents: .date)
                    TextField("Your name", text: $displayName).textInputAutocapitalization(.words).onChange(of: displayName) { scheduleAgain() }
                }
                Section("DAILY REMINDER") {
                    DatePicker("Remind me at", selection: Binding(get: { reminderDate }, set: { reminderHour = Calendar.current.component(.hour, from: $0); reminderMinute = Calendar.current.component(.minute, from: $0); scheduleAgain() }), displayedComponents: .hourAndMinute)
                    Button("Turn on daily notifications") { Task { await enableNotifications() } }.foregroundStyle(green)
                }
                Section { Text("Daymark schedules a rolling set of daily reminders on your device. Open the app now and then so future reminders reflect your updated countdown.").font(.footnote).foregroundStyle(.secondary) }
                Section { Button("Edit setup") { didFinishSetup = false }.foregroundStyle(green) }
            }.scrollContentBackground(.hidden).background(cream).navigationTitle("Your countdown")
        }
    }
    private func datePickerCard(title: String, date: Binding<Date>) -> some View {
        VStack(alignment: .leading, spacing: 8) { Text(title).font(.system(size: 9, weight: .bold)).tracking(1).foregroundStyle(.secondary); DatePicker("", selection: date, in: Date()..., displayedComponents: .date).labelsHidden().datePickerStyle(.compact) }.frame(maxWidth: .infinity, alignment: .leading).padding(14).background(.white.opacity(0.85), in: RoundedRectangle(cornerRadius: 15))
    }
    private func enableNotifications() async {
        let center = UNUserNotificationCenter.current()
        do {
            let granted = try await center.requestAuthorization(options: [.alert, .sound, .badge])
            if granted { await reschedule() }
            await MainActor.run { showMessage(granted ? "Daily reminders are on 🔔" : "You can enable reminders in iPhone Settings") }
        } catch { await MainActor.run { showMessage("Couldn’t enable reminders") } }
    }
    private func scheduleAgain() { Task { await reschedule() } }
    private func reschedule() async {
        let center = UNUserNotificationCenter.current(); let status = await center.notificationSettings().authorizationStatus
        guard status == .authorized || status == .provisional else { return }
        let fmt = DateFormatter(); fmt.dateFormat = "yyyy-MM-dd"
        let date = fmt.date(from: retirementDate) ?? targetDate
        let now = Calendar.current.startOfDay(for: Date()); let count = max(0, Calendar.current.dateComponents([.day], from: now, to: date).day ?? 0)
        center.removePendingNotificationRequests(withIdentifiers: (0..<60).map { "daymark-\($0)" })
        for i in 0..<min(count + 1, 60) {
            guard let day = Calendar.current.date(byAdding: .day, value: i, to: now), let fire = Calendar.current.date(bySettingHour: reminderHour, minute: reminderMinute, second: 0, of: day), fire > Date() else { continue }
            let left = max(0, count - i); let c = UNMutableNotificationContent(); c.title = "Your retirement countdown"; c.body = displayName.isEmpty ? "\(left) more \(left == 1 ? "day" : "days"). You are almost there." : "\(left) more \(left == 1 ? "day" : "days"), \(displayName). You are almost there."; c.sound = .default
            let comps = Calendar.current.dateComponents([.year,.month,.day,.hour,.minute], from: fire)
            try? await center.add(UNNotificationRequest(identifier: "daymark-\(i)", content: c, trigger: UNCalendarNotificationTrigger(dateMatching: comps, repeats: false)))
        }
    }
    private func showMessage(_ text: String) { withAnimation { notificationMessage = text }; DispatchQueue.main.asyncAfter(deadline: .now() + 2.4) { withAnimation { notificationMessage = nil } } }
}

