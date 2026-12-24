import SwiftUI
import UIKit
import UserNotifications

struct ReminderDraft {
    var enabled: Bool
    var time: Date
    private static let identifier = "daily-study-reminder"
    @MainActor private static var pending: Task<Void, Never>?

    init(defaultEnabled: Bool = false) {
        let defaults = UserDefaults.standard
        if defaults.object(forKey: "reminderEnabled") != nil {
            enabled = defaults.bool(forKey: "reminderEnabled")
        } else {
            enabled = defaultEnabled
        }
        let saved = defaults.string(forKey: "reminderTime") ?? "19:30"
        let parts = saved.split(separator: ":").compactMap { Int($0) }
        time = Calendar.current.date(bySettingHour: parts.first ?? 19, minute: parts.last ?? 30,
                                     second: 0, of: Date()) ?? Date()
    }

    init(enabled: Bool, time: Date) {
        self.enabled = enabled
        self.time = time
    }

    @MainActor func save(foxName: String) async throws {
        let previous = Self.pending
        let operation = Task {
            await previous?.value
            try await apply(foxName: foxName)
        }
        Self.pending = Task { _ = await operation.result }
        try await operation.value
    }

    @MainActor static func reset() async {
        let previous = pending
        let operation = Task {
            await previous?.value
            let center = UNUserNotificationCenter.current()
            center.removePendingNotificationRequests(withIdentifiers: [identifier])
            center.removeDeliveredNotifications(withIdentifiers: [identifier])
            UserDefaults.standard.removeObject(forKey: "reminderEnabled")
            UserDefaults.standard.removeObject(forKey: "reminderTime")
        }
        pending = operation
        await operation.value
    }

    @MainActor private func apply(foxName: String) async throws {
        let center = UNUserNotificationCenter.current()
        let defaults = UserDefaults.standard
        let components = Calendar.current.dateComponents([.hour, .minute], from: time)
        if enabled {
            #if DEBUG
            if ProcessInfo.processInfo.environment["NINGSHEN_UI_REMINDER_DENIED"] == "1" {
                throw ReminderError.permissionDenied
            }
            #endif
            let allowed = try await center.requestAuthorization(options: [.alert, .sound])
            guard allowed else { throw ReminderError.permissionDenied }
            let content = UNMutableNotificationContent()
            content.title = "凝神"
            content.body = "\(foxName)已经在蒲团上坐好了"
            content.sound = .default
            let trigger = UNCalendarNotificationTrigger(dateMatching: components, repeats: true)
            try await center.add(UNNotificationRequest(identifier: Self.identifier, content: content, trigger: trigger))
        } else {
            center.removePendingNotificationRequests(withIdentifiers: [Self.identifier])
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
    private enum Modal: Hashable, Identifiable {
        case editor(SettingsEditor.Field), feedback
        var id: Self { self }
    }

    @ObservedObject var log: StudyLog
    @Environment(\.horizontalSizeClass) private var horizontalSize
    private var prefs = AppPreferences()
    private static let filingNumber = (Bundle.main.object(forInfoDictionaryKey: "NingShenFilingNumber") as? String ?? "")
        .trimmingCharacters(in: .whitespacesAndNewlines)
    @AppStorage("reminderEnabled") private var reminderEnabled = false
    @AppStorage("reminderTime") private var reminderTime = "19:30"
    @State private var showClear = false
    @State private var failure = false
    @State private var clearing = false
    @State private var modal: Modal?
    @State private var feedback = FeedbackClient.Draft()
    @State private var feedbackSending = false
    @State private var feedbackSucceeded = false

    init(log: StudyLog) { self.log = log }

    private var mainContent: some View {
        GeometryReader { geometry in
            let tablet = geometry.size.width >= 700
            let wide = geometry.size.width >= 840 && geometry.size.width > geometry.size.height
            ScrollView {
                settings(tablet: tablet, wide: wide, width: geometry.size.width)
                    .frame(maxWidth: tablet ? 1160 : 620, alignment: .leading)
                    .padding(24)
                    .frame(maxWidth: .infinity)
            }
            .scrollIndicators(.hidden)
        }
        .background(Ink.paper.ignoresSafeArea())
        .foregroundStyle(Ink.text)
        .toolbar(.hidden, for: .navigationBar)
        .buttonStyle(.plain)
        .alert("清除全部学习数据？", isPresented: $showClear) {
            Button("清除", role: .destructive, action: clear)
            Button("取消", role: .cancel) {}
        } message: { Text("学习记录、修为、狐谱、请假和装扮都会被删除，且无法恢复。") }
        .alert("暂时无法清除学习数据", isPresented: $failure) { Button("好", role: .cancel) {} }
    }

    var body: some View {
        if #available(iOS 16.4, *) {
            contentWithFeedbackNotice.fullScreenCover(item: $modal) { selected in
                modalContent(selected, showsBackdrop: true)
                    .presentationBackground(.clear)
            }
        } else {
            contentWithFeedbackNotice.sheet(item: $modal) { selected in
                modalContent(selected, showsBackdrop: false)
                    .presentationDetents([.medium, .large])
            }
        }
    }

    private var contentWithFeedbackNotice: some View {
        mainContent
            .overlay(alignment: .bottom) {
                if feedbackSucceeded {
                    Text("反馈已提交").font(.subheadline)
                        .padding(.horizontal, 18).padding(.vertical, 12)
                        .foregroundStyle(Ink.paper).background(Ink.text, in: Capsule())
                        .padding(.bottom, 14)
                        .allowsHitTesting(false)
                }
            }
            .task(id: feedbackSucceeded) {
                guard feedbackSucceeded else { return }
                do { try await Task.sleep(for: .seconds(3)) }
                catch { return }
                feedbackSucceeded = false
            }
    }

    @ViewBuilder private func modalContent(_ selected: Modal, showsBackdrop: Bool) -> some View {
        switch selected {
        case .editor(let field):
            SettingsEditor(field: field, showsBackdrop: showsBackdrop)
        case .feedback:
            SettingsDialog(showsBackdrop: showsBackdrop, isBusy: $feedbackSending) {
                FeedbackForm(draft: $feedback, sending: $feedbackSending) {
                    modal = nil
                    feedbackSucceeded = true
                }
            }
        }
    }

    @ViewBuilder private func settings(tablet: Bool, wide: Bool, width: CGFloat) -> some View {
        if wide {
            HStack(alignment: .top, spacing: 24) {
                profile(wide: true).frame(width: min(360, width * 0.29))
                VStack(spacing: 20) {
                    practiceSettings
                    otherSettings
                }.frame(maxWidth: .infinity)
                VStack(alignment: .leading, spacing: 20) {
                    reminderSettings
                    localDataNote
                }.frame(maxWidth: .infinity)
            }
        } else {
            VStack(alignment: .leading, spacing: tablet ? 22 : 14) {
                settingsTitle(tablet: tablet)
                if tablet {
                    profile(wide: false)
                    HStack(alignment: .top, spacing: 24) {
                        VStack(spacing: 20) {
                            practiceSettings
                            otherSettings
                        }.frame(maxWidth: .infinity)
                        VStack(alignment: .leading, spacing: 20) {
                            reminderSettings
                            localDataNote
                        }.frame(maxWidth: .infinity)
                    }
                } else {
                    practiceSettings
                    reminderSettings
                    otherSettings
                }
            }
        }
    }

    private func settingsTitle(tablet: Bool) -> some View {
        Text("我的")
            .scaledFont(tablet ? 40 : 26, weight: .bold, relativeTo: tablet ? .largeTitle : .title)
            .tracking(tablet ? 6 : 0)
            .accessibilityAddTraits(.isHeader)
    }

    private func profile(wide: Bool) -> some View {
        let tails = PracticeRules.tails(hours: Double(log.practice.minutes) / 60, goal: prefs.goalHours)
        let layout = wide ? AnyLayout(VStackLayout(spacing: 18)) : AnyLayout(HStackLayout(spacing: 28))
        return VStack(alignment: .leading, spacing: 18) {
            if wide { settingsTitle(tablet: true) }
            layout {
                AningFox(tails: tails, coat: prefs.coat, cushion: prefs.cushion, ornament: prefs.ornament,
                         dimmed: log.practice.dimmed)
                    .frame(width: wide ? 192 : 220)
                VStack(alignment: wide ? .center : .leading, spacing: 10) {
                    Text("\(prefs.foxName) · \(PracticeRules.names[tails - 1])").font(.title2.bold())
                    Text("陪你静坐了 \(PracticeRules.duration(log.practice.minutes))")
                        .font(.footnote).foregroundStyle(Ink.muted)
                    HStack {
                        profileStat("连续打卡", value: log.streak)
                        profileStat("学习天数", value: log.studyDays())
                        profileStat("灵石", value: log.practice.stones, color: Ink.gold)
                    }
                    .padding(.vertical, 14)
                    .background(Ink.paper, in: RoundedRectangle(cornerRadius: 22))
                }
                .frame(maxWidth: .infinity)
            }
        }
        .padding(24)
        .background(Ink.soft, in: RoundedRectangle(cornerRadius: 32))
    }

    private func profileStat(_ label: String, value: Int, color: Color = Ink.text) -> some View {
        VStack(spacing: 6) {
            Text("\(value)").font(.title2).monospacedDigit().foregroundStyle(color)
            Text(label).font(.footnote).foregroundStyle(Ink.muted)
        }
        .frame(maxWidth: .infinity)
    }

    private var localDataNote: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("学习数据只保存在这台设备上").font(.headline)
            Text("学习记录和修为都留在本机。清除数据前，请再想一想。")
                .font(.subheadline).foregroundStyle(Ink.muted)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func section<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(.footnote).foregroundStyle(Ink.muted).accessibilityAddTraits(.isHeader)
            VStack(spacing: 0, content: content).studyCard()
        }
    }

    private var practiceSettings: some View {
        section("修行") {
            NavigationLink { GoalSetup(log: log, firstRun: false) } label: {
                row("修行目标", detail: goalLabel)
            }
            Divider()
            Button { modal = .editor(.dailyGoal) } label: { row("每日目标", detail: "\(prefs.dailyGoal.formatted()) 小时") }
                .accessibilityIdentifier("editDailyGoal")
                .accessibilityValue("\(prefs.dailyGoal.formatted()) 小时")
            Divider()
            Button { modal = .editor(.name) } label: { row("狐狸的名字", detail: prefs.foxName) }
                .accessibilityIdentifier("editFoxName")
                .accessibilityValue(prefs.foxName)
            Divider()
            NavigationLink { DecorScreen(log: log, shop: false) } label: { row("书斋装扮") }
        }
    }

    private var reminderSettings: some View {
        section("提醒与声音") {
            Group {
                Button { modal = .editor(.reminder) } label: {
                    row("每日提醒", detail: reminderEnabled ? reminderTime : "不提醒")
                }
                .accessibilityIdentifier("editDailyReminder")
                Divider()
                Menu {
                    Picker("走神提醒语气", selection: binding(\.reminderTone)) {
                        ForEach(Self.reminderTones, id: \.self) { Text($0).tag($0) }
                    }
                } label: {
                    row("走神提醒语气", detail: prefs.reminderTone, accessory: .menu)
                }
                .accessibilityIdentifier("reminderTone")
                .accessibilityValue(prefs.reminderTone)
                .accessibilityHint("双击打开语气选项")
            }
            Divider()
            Toggle("在座提醒", isOn: binding(\.cameraEnabled)).frame(minHeight: 48)
            Divider()
            Toggle(isOn: binding(\.allowBackgroundFocus)) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("后台与熄屏继续计时")
                    Text("开启后，锁屏或切出查资料时继续计时；关闭则离开页面立即暂停")
                        .font(.caption)
                        .foregroundStyle(Ink.muted)
                }
            }
            .padding(.vertical, 6)
            .frame(minHeight: 56)
            .accessibilityIdentifier("allowBackgroundFocusToggle")
            Divider()
            NavigationLink { CameraCheckScreen() } label: { row("摄像头自检") }
                .accessibilityIdentifier("openCameraCheck")
            Divider()
            Menu {
                Picker("专注后休息", selection: binding(\.breakMinutes)) {
                    ForEach(Self.breakOptions, id: \.self) { minutes in
                        Text(minutes == 0 ? "不休息" : "\(minutes) 分钟").tag(minutes)
                    }
                }
            } label: {
                row("专注后休息", detail: prefs.breakMinutes == 0 ? "不休息" : "\(prefs.breakMinutes) 分钟",
                    accessory: .menu)
            }
            .accessibilityIdentifier("breakMinutes")
            .accessibilityValue(prefs.breakMinutes == 0 ? "不休息" : "\(prefs.breakMinutes) 分钟")
            .accessibilityHint("双击打开休息时长选项")
            Toggle("开始和结束的磬声", isOn: binding(\.chime)).frame(minHeight: 48)
            Divider()
            Menu {
                Picker("白噪音", selection: binding(\.noise)) {
                    ForEach(AmbientSound.allCases) { sound in
                        Text(sound == .off ? "关" : sound.title).tag(sound)
                    }
                }
            } label: {
                row("白噪音", detail: prefs.noise == .off ? "关" : prefs.noise.title, accessory: .menu)
            }
            .accessibilityIdentifier("noisePicker")
            .accessibilityValue(prefs.noise == .off ? "关" : prefs.noise.title)
            .accessibilityHint("双击打开白噪音选项")
        }
    }

    private var otherSettings: some View {
        section("其他") {
            row("深色模式", detail: "跟随系统", accessory: .none)
            Divider()
            Button { modal = .feedback } label: { row("反馈与客服") }
                .accessibilityIdentifier("openFeedback")
            Divider()
            NavigationLink { PolicyScreen(title: "隐私政策", document: "privacy") } label: { row("隐私政策") }
            Divider()
            NavigationLink { PolicyScreen(title: "用户协议", document: "terms") } label: { row("用户协议") }
            Divider()
            Button(role: .destructive) { showClear = true } label: {
                row("清除全部学习数据").foregroundStyle(Ink.accent)
            }
            .disabled(clearing)
            if !Self.filingNumber.isEmpty, let lookup = URL(string: "https://beian.miit.gov.cn/") {
                VStack(spacing: 4) {
                    Text(Self.filingNumber)
                        .font(.subheadline)
                        .multilineTextAlignment(.center)
                        .textSelection(.enabled)
                    Link(destination: lookup) {
                        Text("工信部备案查询")
                            .font(.subheadline)
                            .padding(.horizontal, 16)
                            .frame(minHeight: 44)
                            .background(Ink.soft, in: Capsule())
                    }
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 8)
            }
        }
    }

    private var goalLabel: String {
        guard let date = prefs.examDate, !prefs.examName.isEmpty else {
            return "长期修行 · \(prefs.goalHours.formatted(.number.grouping(.never))) 小时"
        }
        let parts = log.calendar.dateComponents([.year, .month, .day], from: date)
        return "\(prefs.examName) · \(parts.year ?? 0).\(parts.month ?? 0).\(parts.day ?? 0)"
    }

    private func binding<Value>(_ key: WritableKeyPath<AppPreferences, Value>) -> Binding<Value> {
        Binding(get: { prefs[keyPath: key] }, set: { newValue in
            var settings = prefs
            settings[keyPath: key] = newValue
        })
    }

    private enum RowAccessory { case none, navigation, menu }
    private static let reminderTones = ["温柔", "严格", "幽默"]
    private static let breakOptions = [0, 5, 10]

    private func row(_ title: String, detail: String = "", accessory: RowAccessory = .navigation) -> some View {
        HStack {
            Text(title)
            Spacer()
            Text(detail).foregroundStyle(Ink.muted)
            switch accessory {
            case .navigation:
                Image(systemName: "chevron.right").font(.caption).foregroundStyle(Ink.muted)
            case .menu:
                Image(systemName: "chevron.up.chevron.down").font(.caption).foregroundStyle(Ink.muted)
            case .none:
                EmptyView()
            }
        }
        .frame(minHeight: horizontalSize == .regular ? 56 : 48)
        .contentShape(Rectangle())
    }

    private func clear() {
        guard !clearing else { return }
        do {
            try log.clear()
            clearing = true
            Task {
                defer { clearing = false }
                await ReminderDraft.reset()
                prefs.reset()
            }
        } catch {
            SupportDiagnostics.record("清除学习数据失败")
            failure = true
        }
    }
}

private struct SettingsDialog<Content: View>: View {
    @Environment(\.dismiss) private var dismiss
    let showsBackdrop: Bool
    @Binding var isBusy: Bool
    let content: Content

    init(showsBackdrop: Bool, isBusy: Binding<Bool>, @ViewBuilder content: () -> Content) {
        self.showsBackdrop = showsBackdrop
        _isBusy = isBusy
        self.content = content()
    }

    var body: some View {
        ZStack {
            if showsBackdrop {
                Ink.color(0x181614).opacity(0.45)
                    .ignoresSafeArea()
                    .onTapGesture { if !isBusy { dismiss() } }
                    .accessibilityHidden(true)
            } else {
                Ink.paper.ignoresSafeArea()
            }
            ViewThatFits(in: .vertical) {
                content
                ScrollView { content }.scrollIndicators(.hidden)
            }
            .frame(maxWidth: 480)
            .padding(24)
        }
        .interactiveDismissDisabled(isBusy)
        .accessibilityAction(.escape) { if !isBusy { dismiss() } }
    }
}

private struct SettingsEditor: View {
    enum Field: String, Hashable {
        case name = "狐狸的名字", dailyGoal = "每日目标", reminder = "每日提醒"
    }

    @Environment(\.dismiss) private var dismiss
    private var prefs = AppPreferences()
    let field: Field
    let showsBackdrop: Bool
    @State private var name: String
    @State private var hours: Double
    @State private var reminder = ReminderDraft()
    @State private var saving = false
    @State private var status: String?
    @State private var needsSettings = false

    init(field: Field, showsBackdrop: Bool) {
        self.field = field
        self.showsBackdrop = showsBackdrop
        let prefs = AppPreferences()
        _name = State(initialValue: prefs.foxName)
        _hours = State(initialValue: prefs.dailyGoal)
    }

    var body: some View {
        SettingsDialog(showsBackdrop: showsBackdrop, isBusy: $saving) {
            panel
        }
    }

    private var panel: some View {
        VStack(spacing: 20) {
            Text(field.rawValue).font(.title3.weight(.medium))
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("settingsEditorTitle")
            controls
            if let status {
                Text(status).font(.footnote).foregroundStyle(Ink.accent)
            }
            if needsSettings, let url = URL(string: UIApplication.openSettingsURLString) {
                Link("去设置开启通知", destination: url)
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(Ink.accent)
                    .frame(minHeight: 44)
                    .accessibilityIdentifier("openReminderSettings")
            }
            HStack(spacing: 12) {
                Button { dismiss() } label: {
                    Text("取消").frame(maxWidth: .infinity, minHeight: 56)
                        .background(Ink.soft, in: RoundedRectangle(cornerRadius: 16))
                        .contentShape(Rectangle())
                }
                Button(action: save) {
                    Text("保存").frame(maxWidth: .infinity, minHeight: 56)
                        .foregroundStyle(Ink.paper)
                        .background(Ink.text, in: RoundedRectangle(cornerRadius: 16))
                        .contentShape(Rectangle())
                }
            }
            .buttonStyle(.plain)
        }
        .foregroundStyle(Ink.text)
        .padding(24)
        .frame(maxWidth: .infinity)
        .background(Ink.card, in: RoundedRectangle(cornerRadius: 20))
        .disabled(saving)
    }

    @ViewBuilder private var controls: some View {
        switch field {
        case .name:
            TextField("阿凝", text: $name)
                .font(.title3)
                .padding(.horizontal, 14)
                .frame(minHeight: 54)
                .background(Ink.paper, in: RoundedRectangle(cornerRadius: 14))
                .accessibilityIdentifier("foxNameDraft")
                .submitLabel(.done)
                .onSubmit(save)
        case .dailyGoal:
            HStack(spacing: 16) {
                goalButton("−", label: "减少半小时", step: -0.5, enabled: hours > 0.5)
                Text("\(hours.formatted()) 小时").font(.title3).monospacedDigit()
                    .accessibilityIdentifier("dailyGoalDraft")
                goalButton("+", label: "增加半小时", step: 0.5, enabled: hours < 12)
            }
        case .reminder:
            VStack(spacing: 0) {
                Toggle("每日提醒", isOn: $reminder.enabled)
                    .tint(Ink.text)
                    .frame(minHeight: 56)
                    .accessibilityIdentifier("dailyReminderSwitch")
                DatePicker("提醒时间", selection: $reminder.time, displayedComponents: .hourAndMinute)
                    .environment(\.locale, Locale(identifier: "zh_CN"))
                    .frame(minHeight: 56)
                    .accessibilityIdentifier("dailyReminderTime")
            }
        }
    }

    private func goalButton(_ text: String, label: String, step: Double, enabled: Bool) -> some View {
        Button { hours = min(12, max(0.5, hours + step)) } label: {
            Text(text).font(.title3)
                .frame(width: 44, height: 44)
                .background(Ink.soft, in: Circle())
                .overlay(Circle().strokeBorder(Ink.controlLine))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0.35)
    }

    private func save() {
        guard !saving else { return }
        switch field {
        case .name:
            let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
            prefs.foxName = trimmed.isEmpty ? "阿凝" : String(trimmed.prefix(12))
            dismiss()
        case .dailyGoal:
            prefs.dailyGoal = hours
            dismiss()
        case .reminder:
            status = nil
            needsSettings = false
            saving = true
            Task {
                defer { saving = false }
                do {
                    try await reminder.save(foxName: prefs.foxName)
                    dismiss()
                } catch {
                    SupportDiagnostics.record("设置每日提醒失败")
                    #if DEBUG
                    print("NINGSHEN_REMINDER_SAVE_FAILED", error.localizedDescription)
                    #endif
                    status = error.localizedDescription
                    if let reminderError = error as? ReminderDraft.ReminderError {
                        switch reminderError {
                        case .permissionDenied:
                            needsSettings = true
                            reminder.enabled = false
                        }
                    }
                }
            }
        }
    }
}

private struct FeedbackForm: View {
    @Environment(\.dismiss) private var dismiss
    @Binding var draft: FeedbackClient.Draft
    @Binding var sending: Bool
    let submitted: () -> Void
    @State private var failure = false

    var body: some View {
        VStack(spacing: 12) {
            Text("反馈与客服").font(.title3.weight(.medium)).accessibilityAddTraits(.isHeader)
            if let origin = FeedbackClient.origin {
                ZStack(alignment: .topLeading) {
                    TextEditor(text: $draft.message)
                        .scrollContentBackground(.hidden)
                        .frame(height: 120)
                        .accessibilityLabel("反馈内容")
                    if draft.message.isEmpty {
                        Text("说说你遇到的问题或建议").font(.subheadline).foregroundStyle(Ink.muted)
                            .padding(8).allowsHitTesting(false).accessibilityHidden(true)
                    }
                }
                .padding(6)
                .background(Ink.paper, in: RoundedRectangle(cornerRadius: 14))
                .disabled(sending)
                if draft.message.utf16.count > FeedbackClient.Draft.maxLength {
                    Text("反馈最多可填写 1000 字").font(.footnote).foregroundStyle(Ink.accent)
                }
                Toggle("附带应用版本和近期异常摘要", isOn: $draft.includeDiagnostics)
                    .font(.subheadline).frame(minHeight: 44).disabled(sending)
                if failure {
                    Text("暂未收到提交确认，内容已保留，可以重试。")
                        .font(.footnote).foregroundStyle(Ink.accent)
                }
                Button(sending ? "正在提交…" : "提交反馈") { submit(to: origin) }
                    .buttonStyle(StudyButton())
                    .disabled(sending || !draft.canSubmit)
                Button("取消") { dismiss() }
                    .font(.subheadline)
                    .foregroundStyle(Ink.muted)
                    .frame(minWidth: 88, minHeight: 44)
                    .contentShape(Rectangle())
                    .disabled(sending)
                    .accessibilityLabel("关闭反馈")
                    .accessibilityIdentifier("closeFeedback")
            } else {
                Text("在线反馈暂未开放。")
                Button("关闭") { dismiss() }.frame(minHeight: 44)
                    .accessibilityIdentifier("closeFeedback")
            }
        }
        .foregroundStyle(Ink.text)
        .padding(24)
        .frame(maxWidth: .infinity)
        .background(Ink.card, in: RoundedRectangle(cornerRadius: 24))
        .onChange(of: draft.message) { _ in failure = false }
        .onChange(of: draft.includeDiagnostics) { _ in failure = false }
    }

    private func submit(to origin: URL) {
        guard !sending, let payload = draft.payloadForSubmission() else { return }
        sending = true
        failure = false
        Task {
            defer { sending = false }
            do {
                _ = try await FeedbackClient.send(payload, to: origin)
                draft = FeedbackClient.Draft()
                submitted()
            } catch { failure = true }
        }
    }
}
