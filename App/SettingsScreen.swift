import SwiftUI
import UserNotifications

struct ReminderDraft {
    var enabled: Bool
    var time: Date

    init() {
        let defaults = UserDefaults.standard
        enabled = defaults.bool(forKey: "reminderEnabled")
        let saved = defaults.string(forKey: "reminderTime") ?? "19:30"
        let parts = saved.split(separator: ":").compactMap { Int($0) }
        time = Calendar.current.date(bySettingHour: parts.first ?? 19, minute: parts.last ?? 30,
                                     second: 0, of: Date()) ?? Date()
    }

    @MainActor func save() async throws {
        let center = UNUserNotificationCenter.current()
        let defaults = UserDefaults.standard
        let identifier = "daily-study-reminder"
        let components = Calendar.current.dateComponents([.hour, .minute], from: time)
        if enabled {
            let allowed = try await center.requestAuthorization(options: [.alert, .sound])
            guard allowed else { throw ReminderError.permissionDenied }
            let content = UNMutableNotificationContent()
            content.title = "凝神"
            content.body = "阿凝在蒲团上等你。"
            content.sound = .default
            let trigger = UNCalendarNotificationTrigger(dateMatching: components, repeats: true)
            try await center.add(UNNotificationRequest(identifier: identifier, content: content, trigger: trigger))
        } else {
            center.removePendingNotificationRequests(withIdentifiers: [identifier])
        }
        defaults.set(enabled, forKey: "reminderEnabled")
        defaults.set(String(format: "%02d:%02d", components.hour ?? 19, components.minute ?? 30), forKey: "reminderTime")
    }

    enum ReminderError: LocalizedError {
        case permissionDenied
        var errorDescription: String? { "请在 iOS 设置中允许凝神发送通知。" }
    }
}

struct SettingsScreen: View {
    @ObservedObject var log: StudyLog
    @Environment(\.horizontalSizeClass) private var horizontalSize
    private var prefs = AppPreferences()
    @AppStorage("reminderEnabled") private var reminderEnabled = false
    @AppStorage("reminderTime") private var reminderTime = "19:30"
    @State private var showClear = false
    @State private var editName = false
    @State private var name = ""
    @State private var failure = false
    @State private var editDailyGoal = false

    init(log: StudyLog) { self.log = log }

    var body: some View {
        StudyPage("我的") {
            if horizontalSize == .regular {
                VStack(spacing: 6) {
                    let tails = PracticeRules.tails(hours: Double(log.practice.minutes) / 60, goal: prefs.goalHours)
                    AningFox(tails: tails, coat: prefs.coat, cushion: prefs.cushion, ornament: prefs.ornament)
                        .frame(width: 110)
                    Text("\(prefs.foxName) · \(PracticeRules.names[tails - 1])").font(.title2.bold())
                    Text("陪你静坐了 \(PracticeRules.duration(log.totalMinutes))")
                        .font(.footnote).foregroundStyle(Ink.muted)
                }
                .frame(maxWidth: .infinity)
                .studyCard()
            }
            Text("修行").font(.footnote).foregroundStyle(Ink.muted)
            VStack(spacing: 0) {
                NavigationLink { GoalSetup(log: log, firstRun: false) } label: {
                    row("修行目标", detail: goalLabel)
                }
                Divider()
                Button { editDailyGoal = true } label: { row("每日目标", detail: "\(prefs.dailyGoal.formatted()) 小时") }
                Divider()
                Button { name = prefs.foxName; editName = true } label: { row("狐狸的名字", detail: prefs.foxName) }
                Divider()
                NavigationLink { DecorScreen(log: log, shop: false) } label: { row("书斋装扮") }
            }
            .studyCard()
            Text("提醒与声音").font(.footnote).foregroundStyle(Ink.muted)
            VStack(spacing: 0) {
                NavigationLink { ReminderSettings() } label: {
                    row("每日提醒", detail: reminderEnabled ? reminderTime : "不提醒")
                }
                Divider()
                Button {
                    prefs.reminderTone = prefs.reminderTone == "温柔" ? "严格" :
                        prefs.reminderTone == "严格" ? "幽默" : "温柔"
                } label: {
                    row("走神提醒语气", detail: prefs.reminderTone)
                }
                .accessibilityIdentifier("reminderTone")
                .accessibilityValue(prefs.reminderTone)
                Toggle("在座提醒", isOn: binding(\.cameraEnabled)).frame(minHeight: 48)
                NavigationLink { CameraCheckScreen() } label: { row("摄像头自检") }
                    .accessibilityIdentifier("openCameraCheck")
                Divider()
                Button {
                    prefs.breakMinutes = prefs.breakMinutes == 5 ? 10 : prefs.breakMinutes == 10 ? 0 : 5
                } label: {
                    row("专注后休息", detail: prefs.breakMinutes == 0 ? "不休息" : "\(prefs.breakMinutes) 分钟")
                }
                Toggle("开始和结束的磬声", isOn: binding(\.chime)).frame(minHeight: 48)
                Divider()
                Button { prefs.noise = prefs.noise.next } label: {
                    row("白噪音", detail: prefs.noise == .off ? "关" : prefs.noise.title)
                }
            }
            .studyCard()
            Text("其他").font(.footnote).foregroundStyle(Ink.muted)
            VStack(spacing: 0) {
                row("深色模式", detail: "跟随系统")
                Divider()
                NavigationLink { FeedbackScreen() } label: { row("反馈与客服") }
                Divider()
                NavigationLink { PolicyScreen(title: "隐私政策", document: "privacy") } label: { row("隐私政策") }
                Divider()
                NavigationLink { PolicyScreen(title: "用户协议", document: "terms") } label: { row("用户协议") }
                Divider()
                Button(role: .destructive) { showClear = true } label: {
                    row("清除全部学习数据").foregroundStyle(Ink.accent)
                }
            }
            .studyCard()
        }
        .buttonStyle(.plain)
        .sheet(isPresented: $editDailyGoal) {
            DailyGoalSheet(hours: binding(\.dailyGoal))
                .presentationDetents([.height(255), .medium])
                .presentationDragIndicator(.visible)
        }
        .alert("狐狸的名字", isPresented: $editName) {
            TextField("阿凝", text: $name)
            Button("保存") {
                let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
                prefs.foxName = trimmed.isEmpty ? "阿凝" : String(trimmed.prefix(12))
            }
            Button("取消", role: .cancel) {}
        }
        .alert("清除全部学习数据？", isPresented: $showClear) {
            Button("清除", role: .destructive, action: clear)
            Button("取消", role: .cancel) {}
        } message: { Text("学习记录、修为、狐谱、请假和装扮都会被删除，且无法恢复。") }
        .alert("暂时无法清除学习数据", isPresented: $failure) { Button("好", role: .cancel) {} }
    }

    private var goalLabel: String {
        guard let date = prefs.examDate else { return "长期修行" }
        let parts = log.calendar.dateComponents([.year, .month, .day], from: date)
        return "\(prefs.examName) · \(parts.year ?? 0).\(parts.month ?? 0).\(parts.day ?? 0)"
    }

    private func binding<Value>(_ key: WritableKeyPath<AppPreferences, Value>) -> Binding<Value> {
        Binding(get: { prefs[keyPath: key] }, set: { newValue in
            var settings = prefs
            settings[keyPath: key] = newValue
        })
    }

    private func row(_ title: String, detail: String = "") -> some View {
        HStack {
            Text(title)
            Spacer()
            Text(detail).foregroundStyle(Ink.muted)
            if title != "深色模式" { Image(systemName: "chevron.right").font(.caption).foregroundStyle(Ink.muted) }
        }
        .frame(minHeight: 48)
        .contentShape(Rectangle())
    }

    private func clear() {
        do {
            try log.clear()
            var reminder = ReminderDraft()
            reminder.enabled = false
            Task { try? await reminder.save() }
            prefs.reset()
        } catch {
            SupportDiagnostics.record("清除学习数据失败")
            failure = true
        }
    }
}

private struct DailyGoalSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Binding var hours: Double
    @State private var draft: Double

    init(hours: Binding<Double>) {
        _hours = hours
        _draft = State(initialValue: hours.wrappedValue)
    }

    var body: some View {
        StudyPage("每日目标") {
            Stepper("\(draft.formatted()) 小时", value: $draft, in: 0.5...12, step: 0.5)
                .studyCard()
            Button("保存") { hours = draft; dismiss() }.buttonStyle(StudyButton())
        }
    }
}

struct ReminderSettings: View {
    @Environment(\.dismiss) private var dismiss
    @State private var draft = ReminderDraft()
    @State private var status: String?
    @State private var saving = false

    var body: some View {
        StudyPage("每日提醒", detail: true) {
            VStack {
                Toggle("每天提醒我", isOn: $draft.enabled)
                DatePicker("提醒时间", selection: $draft.time, displayedComponents: .hourAndMinute)
                    .disabled(!draft.enabled)
            }
            .studyCard()
            Button("保存") {
                saving = true
                Task {
                    defer { saving = false }
                    do { try await draft.save(); dismiss() }
                    catch {
                        SupportDiagnostics.record("设置每日提醒失败")
                        status = error.localizedDescription
                    }
                }
            }
            .buttonStyle(StudyButton()).disabled(saving)
            if let status { Text(status).foregroundStyle(Ink.accent) }
        }
    }
}

struct GoalSetup: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject var log: StudyLog
    let firstRun: Bool
    let newCycle: Bool
    private var prefs = AppPreferences()
    @State private var step = 0
    @State private var name = "阿凝"
    @State private var hasExam = false
    @State private var exam = "考公"
    @State private var examDate = Calendar.current.date(byAdding: .day, value: 120, to: Date()) ?? Date()
    @State private var daily = 4.0
    @State private var total = 500.0
    @State private var reminder = ReminderDraft()
    @State private var consent = false
    @State private var saving = false

    init(log: StudyLog, firstRun: Bool, newCycle: Bool = false) {
        self.log = log
        self.firstRun = firstRun
        self.newCycle = newCycle
    }

    private var goalHours: Double {
        guard hasExam else { return total }
        let today = log.calendar.startOfDay(for: Date())
        let end = log.calendar.startOfDay(for: examDate)
        let days = log.calendar.dateComponents([.day], from: today, to: end).day ?? 1
        return daily * Double(max(1, days))
    }

    var body: some View {
        if firstRun {
            NavigationStack { content }
        } else {
            content
        }
    }

    private var content: some View {
        StudyPage(step == 0 ? "第一次见面" : step == 1 ? "定一个修行目标" : "九条尾巴的时间表", detail: !firstRun) {
            if step == 0 { introduction }
            if step == 1 { goalForm }
            if step == 2 { schedule }
            Button(step == 2 ? "开始修行" : "继续", action: advance)
                .buttonStyle(StudyButton())
                .disabled(saving || (step == 0 && !consent))
                .opacity(step == 0 && !consent ? 0.5 : 1)
            if step > (firstRun ? 0 : 1) { Button("上一步") { step -= 1 }.frame(minHeight: 44) }
        }
        .onAppear {
            if !firstRun && step == 0 {
                step = 1
                name = prefs.foxName
                daily = prefs.dailyGoal
                if newCycle {
                    hasExam = true
                } else {
                    if let saved = prefs.examDate {
                        hasExam = true
                        examDate = max(saved, Calendar.current.startOfDay(for: Date()))
                    } else { total = min(2000, max(50, prefs.goalHours)) }
                    if !prefs.examName.isEmpty { exam = prefs.examName }
                }
            }
        }
    }

    private var introduction: some View {
        VStack(alignment: .leading, spacing: 14) {
            AningFox().frame(width: 180).frame(maxWidth: .infinity)
            Text("一只白狐，来陪你修行").font(.title2.bold())
            Text("你学一分钟，它就多一分修为。\n考试之前，一起修满九尾。").foregroundStyle(Ink.muted)
            TextField("给它起个名字", text: $name).textFieldStyle(.roundedBorder)
            HStack {
                NavigationLink("隐私政策") { PolicyScreen(title: "隐私政策", document: "privacy") }
                NavigationLink("用户协议") { PolicyScreen(title: "用户协议", document: "terms") }
            }
            Toggle("我已阅读并同意隐私政策和用户协议", isOn: $consent)
        }
        .studyCard()
    }

    private var goalForm: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("九条尾巴会按你的目标分配，最后一条在考前长出").foregroundStyle(Ink.muted)
            Picker("目标类型", selection: $hasExam) {
                Text("长期修行").tag(false)
                Text("备考").tag(true)
            }.pickerStyle(.segmented)
            if hasExam {
                Picker("考什么", selection: $exam) {
                    ForEach(["考公", "考研", "考证", "其他"], id: \.self) { Text($0).tag($0) }
                }
                DatePicker("考试日期", selection: $examDate, in: Calendar.current.startOfDay(for: Date())...,
                           displayedComponents: .date)
            } else {
                Stepper("总目标 \(Int(total)) 小时", value: $total, in: 50...2000, step: 50)
            }
            Stepper("每天学 \(daily.formatted()) 小时", value: $daily, in: 0.5...12, step: 0.5)
            if firstRun {
                Toggle("每天提醒我", isOn: $reminder.enabled)
                if reminder.enabled {
                    DatePicker("提醒时间", selection: $reminder.time, displayedComponents: .hourAndMinute)
                }
            }
            Text("\(goalHours.formatted()) 小时修满九尾").font(.headline)
        }
        .studyCard()
    }

    private var schedule: some View {
        VStack(spacing: 10) {
            ForEach(Array(PracticeRules.thresholds(goalHours).enumerated()), id: \.offset) { index, hours in
                LabeledContent(PracticeRules.names[index],
                               value: hasExam ? "第 \(max(1, Int(ceil(hours / daily)))) 天" : "\(hours.formatted()) 小时")
            }
            Text("越往后越难，最后一尾在修满目标时长时长出").font(.footnote).foregroundStyle(Ink.muted)
        }
        .studyCard()
    }

    private func advance() {
        if step < 2 { step += 1; return }
        saving = true
        Task {
            defer { saving = false }
            if firstRun && reminder.enabled { try? await reminder.save() }
            let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
            prefs.foxName = trimmed.isEmpty ? "阿凝" : String(trimmed.prefix(12))
            prefs.examName = hasExam ? exam : ""
            prefs.examDateValue = hasExam ? examDate.timeIntervalSince1970 : 0
            prefs.dailyGoal = daily
            prefs.goalHours = goalHours
            prefs.onboarded = true
            dismiss()
        }
    }
}

struct PolicyScreen: View {
    let title: String
    let document: String

    var body: some View {
        StudyPage(title, detail: true) {
            if let url = Bundle.main.url(forResource: document, withExtension: "md"),
               let markdown = try? String(contentsOf: url, encoding: .utf8) {
                VStack(alignment: .leading, spacing: 11) {
                    ForEach(Array(markdown.split(separator: "\n").dropFirst().enumerated()), id: \.offset) { _, raw in
                        let line = String(raw)
                        if line.hasPrefix("#") {
                            Text(line.drop(while: { $0 == "#" || $0 == " " })).font(.headline)
                        } else if let styled = try? AttributedString(markdown: line,
                                         options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace)) {
                            Text(styled).font(.subheadline)
                        }
                    }
                }
                .studyCard()
            } else {
                Text("暂时无法打开文档。").studyCard()
            }
        }
    }
}

struct FeedbackScreen: View {
    @State private var feedback = ""
    @State private var includeDiagnostics = false
    @State private var sending = false
    @State private var receipt: String?
    @State private var failure = false
    @State private var request: FeedbackClient.Payload?

    var body: some View {
        StudyPage("反馈与客服", detail: true) {
            VStack(alignment: .leading, spacing: 12) {
                if let origin = FeedbackClient.origin {
                    TextEditor(text: $feedback)
                        .frame(minHeight: 130)
                        .accessibilityLabel("反馈内容")
                    Text("\(feedback.count) / 1000").font(.footnote).foregroundStyle(Ink.muted)
                    Toggle("附带应用版本和近期异常摘要", isOn: $includeDiagnostics)
                    Button("提交反馈") { submit(to: origin) }
                        .buttonStyle(StudyButton())
                        .disabled(sending || feedback.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || feedback.count > 1000)
                    if let receipt { Text("反馈已提交 · \(receipt)").font(.footnote) }
                    if failure { Text("反馈提交未确认，请重试。").foregroundStyle(Ink.accent) }
                } else {
                    Text("在线反馈暂未开放。")
                }
            }
            .studyCard()
        }
        .onChange(of: feedback) { _ in request = nil }
        .onChange(of: includeDiagnostics) { _ in request = nil }
    }

    private func submit(to origin: URL) {
        let message = feedback.trimmingCharacters(in: .whitespacesAndNewlines)
        let payload = request ?? FeedbackClient.Payload(message: message, includeDiagnostics: includeDiagnostics)
        request = payload
        sending = true
        failure = false
        receipt = nil
        Task {
            defer { sending = false }
            do {
                receipt = try await FeedbackClient.send(payload, to: origin)
                if request?.id == payload.id {
                    request = nil
                    feedback = ""
                }
            } catch { failure = true }
        }
    }
}
