import SwiftUI

struct GoalSetup: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject var log: StudyLog
    let firstRun: Bool
    let newCycle: Bool
    private var prefs = AppPreferences()

    @State private var isNaming: Bool
    @State private var name: String
    @State private var hasExam: Bool
    @State private var exam: String
    @State private var examDate: Date
    @State private var daily: Double
    @State private var total: Double
    @State private var reminder = ReminderDraft(defaultEnabled: true)
    @State private var consent = false
    @State private var saving = false
    @State private var reminderNotice: String?
    private static let exams = ["考公", "考研", "考证", "其他"]

    init(log: StudyLog, firstRun: Bool, newCycle: Bool = false) {
        self.log = log
        self.firstRun = firstRun
        self.newCycle = newCycle
        let prefs = AppPreferences()
        let today = log.calendar.startOfDay(for: Date())
        let defaultExamDate = log.calendar.date(byAdding: .day, value: 120, to: today) ?? today
        let savedExam = firstRun || newCycle ? "考公" : prefs.examName
        let savedDate = firstRun || newCycle ? defaultExamDate : prefs.examDate ?? defaultExamDate
        _isNaming = State(initialValue: firstRun)
        _name = State(initialValue: prefs.foxName)
        _hasExam = State(initialValue: !savedExam.isEmpty)
        _exam = State(initialValue: Self.exams.contains(savedExam) ? savedExam : "其他")
        _examDate = State(initialValue: savedDate >= today ? savedDate : defaultExamDate)
        _daily = State(initialValue: min(12, max(0.5, prefs.dailyGoal)))
        _total = State(initialValue: !savedExam.isEmpty ? 500 : min(2000, max(50, prefs.goalHours)))
    }

    private var goalHours: Double {
        hasExam ? PracticeRules.examGoalHours(on: Date(), examDate: examDate, dailyHours: daily, calendar: log.calendar) : total
    }

    private var goalSummary: String {
        let days = Int(ceil(goalHours / daily))
        let secondTail = max(1, Int(ceil(PracticeRules.thresholds(goalHours)[1] / daily)))
        let lastTail = hasExam ? "最后一尾在考前。" : "最后一尾在修满目标时长时长出。"
        return "还有 \(days) 天。第二尾大约在第 \(secondTail) 天长出，越往后越难，\(lastTail)"
    }

    var body: some View {
        if firstRun { NavigationStack { content } }
        else { content }
    }

    private var content: some View {
        GeometryReader { geometry in
            let tablet = geometry.size.width >= 700
            let wide = geometry.size.width >= 900 && geometry.size.width > geometry.size.height
            StudyPage(isNaming ? "第一次见面" : "定一个修行目标", detail: !firstRun,
                      contentWidth: wide ? 1120 : tablet ? 780 : 620,
                      scrolls: !wide, headerAccessory: { EmptyView() }) {
                if wide {
                    HStack(alignment: .top, spacing: 28) {
                        ScrollView {
                            if isNaming { foxPanel(size: min(390, geometry.size.width * 0.32)) }
                            else { schedule }
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background(Ink.soft, in: RoundedRectangle(cornerRadius: 32))
                        ScrollView {
                            if isNaming {
                                introduction(tablet: true)
                            } else {
                                VStack(spacing: 16) {
                                    goalForm
                                    finishButton
                                }
                            }
                        }
                        .frame(width: min(520, max(320, (geometry.size.width - 76) * 0.46)))
                    }
                    .scrollIndicators(.hidden)
                } else if isNaming {
                    foxPanel(size: tablet ? 320 : 230)
                    introduction(tablet: tablet)
                } else {
                    if tablet { foxPanel(size: 144) }
                    goalForm
                    if tablet { schedule }
                    finishButton
                }
            }
            .id(isNaming)
        }
    }

    private func foxPanel(size: CGFloat) -> some View {
        AningFox(breathing: true)
            .frame(width: size)
            .accessibilityHidden(true)
            .padding(24)
            .frame(maxWidth: .infinity)
            .background(Ink.soft, in: RoundedRectangle(cornerRadius: 32))
    }

    private func introduction(tablet: Bool) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("一只白狐，来陪你修行").font(tablet ? .largeTitle.bold() : .title2.bold())
            Text("你学一分钟，它就多一分修为。\n考试之前，一起修满九尾。").foregroundStyle(Ink.muted)
            Text("给它起个名字").font(.footnote).foregroundStyle(Ink.muted)
            TextField("阿凝", text: $name)
                .padding(.horizontal, 14).frame(minHeight: 54)
                .background(Ink.card, in: RoundedRectangle(cornerRadius: 14))
                .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(Ink.line))
            HStack(spacing: 20) {
                NavigationLink("隐私政策") { PolicyScreen(title: "隐私政策", document: "privacy") }
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
                    .accessibilityIdentifier("onboardingPrivacyLink")
                NavigationLink("用户协议") { PolicyScreen(title: "用户协议", document: "terms") }
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
                    .accessibilityIdentifier("onboardingTermsLink")
            }
            Toggle("我已阅读并同意隐私政策和用户协议", isOn: $consent)
            Button { isNaming = false } label: {
                Text("下一步：定一个修行目标").frame(minHeight: 56)
            }
            .buttonStyle(StudyButton())
            .accessibilityIdentifier("goalSetupNext")
            .disabled(!consent)
            .opacity(consent ? 1 : 0.5)
        }
    }

    private var goalForm: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("九条尾巴会按你的目标分配，最后一条在考前长出").foregroundStyle(Ink.muted)
            HStack(spacing: 4) {
                option("有考试", selected: hasExam) { hasExam = true }
                option("长期修行", selected: !hasExam) { hasExam = false }
            }
            .padding(4)
            .background(Ink.soft, in: RoundedRectangle(cornerRadius: 14))
            if hasExam {
                Text("考什么").font(.footnote).foregroundStyle(Ink.muted)
                HStack(spacing: 8) {
                    ForEach(Self.exams, id: \.self) { choice in
                        option(choice, selected: exam == choice) { exam = choice }
                    }
                }
            }
            VStack(spacing: 0) {
                if hasExam {
                    DatePicker("考试日期", selection: $examDate, in: examDates, displayedComponents: .date)
                        .environment(\.locale, Locale(identifier: "zh_CN"))
                        .frame(minHeight: 58)
                } else {
                    hoursControl("总修行时长", value: $total, range: 50...2000, step: 50)
                }
                Divider()
                hoursControl("每天学多久", value: $daily, range: 0.5...12, step: 0.5)
                if firstRun {
                    Divider()
                    Toggle("每天提醒我", isOn: $reminder.enabled).frame(minHeight: 54)
                    Text("开启后每天按时提醒你，系统会询问是否允许通知。")
                        .font(.caption).foregroundStyle(Ink.muted)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.bottom, 4)
                    DatePicker("提醒时间", selection: $reminder.time, displayedComponents: .hourAndMinute)
                        .environment(\.locale, Locale(identifier: "zh_CN"))
                        .frame(minHeight: 48)
                        .disabled(!reminder.enabled)
                        .accessibilityIdentifier("onboardingReminderTime")
                }
            }
            .padding(.horizontal, 16)
            .background(Ink.card, in: RoundedRectangle(cornerRadius: 18))
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(goalHours.formatted(.number.grouping(.never)))
                        .scaledFont(34, weight: .light, relativeTo: .largeTitle).monospacedDigit()
                    Text("小时修满九尾").font(.subheadline)
                }
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("goalSetupTotalHours")
                Text(goalSummary).font(.footnote).foregroundStyle(Ink.muted)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(18)
            .background(Ink.soft, in: RoundedRectangle(cornerRadius: 18))
        }
    }

    private var examDates: ClosedRange<Date> {
        let today = log.calendar.startOfDay(for: Date())
        let last = log.calendar.date(from: DateComponents(year: 2100, month: 12, day: 31)) ?? today
        return min(today, examDate)...max(today, last, examDate)
    }

    private func option(_ label: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(label).font(.subheadline)
                .frame(maxWidth: .infinity, minHeight: 44)
                .foregroundStyle(selected ? Ink.paper : Ink.text)
                .background(selected ? Ink.text : Ink.card, in: RoundedRectangle(cornerRadius: 12))
                .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(selected ? Color.clear : Ink.controlLine))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func hoursControl(_ label: String, value: Binding<Double>, range: ClosedRange<Double>, step: Double) -> some View {
        let amount = value.wrappedValue
        return HStack(spacing: 6) {
            Text(label).font(.subheadline)
            Spacer(minLength: 4)
            hoursButton("−", label: step == 50 ? "减少五十小时" : "减少半小时", enabled: amount > range.lowerBound) {
                value.wrappedValue = max(range.lowerBound, amount - step)
            }
            Text("\(amount.formatted(.number.grouping(.never))) 小时")
                .font(.subheadline.monospacedDigit()).frame(minWidth: 56)
            hoursButton("+", label: step == 50 ? "增加五十小时" : "增加半小时", enabled: amount < range.upperBound) {
                value.wrappedValue = min(range.upperBound, amount + step)
            }
        }
        .frame(minHeight: 62)
    }

    private func hoursButton(_ symbol: String, label: String, enabled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(symbol).font(.title3).frame(width: 44, height: 44)
                .background(Ink.soft, in: Circle())
                .overlay(Circle().strokeBorder(Ink.controlLine))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0.35)
    }

    private var schedule: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("九条尾巴的时间表").font(.headline).accessibilityAddTraits(.isHeader)
            Text(hasExam ? goalSummary : "不设考试，按总时长慢慢修").font(.title3.bold())
            ForEach(Array(PracticeRules.thresholds(goalHours).enumerated()), id: \.offset) { index, hours in
                HStack(spacing: 12) {
                    Text(PracticeRules.names[index]).fontWeight(.medium).frame(minWidth: 44, alignment: .leading)
                    ProgressView(value: hours, total: max(1, goalHours))
                        .tint(index == 8 ? Ink.accent : Ink.reportHeat[3])
                        .accessibilityHidden(true)
                    Text(tailTiming(index: index, hours: hours))
                        .font(.footnote).foregroundStyle(Ink.muted).frame(minWidth: 78, alignment: .trailing)
                }
                .frame(minHeight: 32)
                .accessibilityElement(children: .combine)
            }
            Text("越往后越难，最后一尾在修满目标时长时长出").font(.footnote).foregroundStyle(Ink.muted)
        }
        .padding(24)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Ink.soft, in: RoundedRectangle(cornerRadius: 32))
    }

    private func tailTiming(index: Int, hours: Double) -> String {
        guard index > 0 else { return "开始时" }
        return hasExam ? "第 \(max(1, Int(ceil(hours / daily)))) 天" : "\(hours.formatted()) 小时"
    }

    private var finishButton: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let reminderNotice {
                VStack(alignment: .leading, spacing: 2) {
                    Text(reminderNotice)
                        .font(.footnote)
                        .foregroundStyle(Ink.accent)
                        .accessibilityIdentifier("onboardingReminderNotice")
                    if let url = URL(string: UIApplication.openSettingsURLString) {
                        Link("去设置开启通知", destination: url)
                            .font(.subheadline.weight(.medium))
                            .frame(minHeight: 44)
                            .accessibilityIdentifier("openReminderSettings")
                    }
                }
            }
            Button { finish() } label: {
                Text("开始修行").frame(minHeight: 56)
            }
            .buttonStyle(StudyButton())
            .disabled(saving)
        }
    }

    private func finish() {
        guard !saving else { return }
        saving = true
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let foxName = trimmed.isEmpty ? "阿凝" : String(trimmed.prefix(12))
        if firstRun || newCycle {
            do { try log.setPracticeStart(on: Date()) }
            catch { SupportDiagnostics.record("保存修行起始日期失败") }
        }
        prefs.foxName = foxName
        prefs.examName = hasExam ? exam : ""
        prefs.setExamDate(hasExam ? examDate : nil)
        prefs.dailyGoal = daily
        prefs.goalHours = goalHours
        prefs.onboarded = true
        if firstRun && reminder.enabled {
            reminderNotice = nil
            let draft = reminder
            Task {
                do {
                    try await draft.save(foxName: foxName)
                    dismiss()
                } catch {
                    SupportDiagnostics.record("设置每日提醒失败")
                    reminder.enabled = false
                    reminderNotice = "未开启每日提醒，可在设置中重新开启。"
                    saving = false
                }
            }
        } else {
            dismiss()
        }
    }
}
