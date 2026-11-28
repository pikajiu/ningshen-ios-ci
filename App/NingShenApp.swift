import SwiftUI
import WidgetKit

@main
struct NingShenApp: App {
    var body: some Scene {
        WindowGroup { StudyHome() }
    }
}

enum Ink {
    static let paper = adaptive(0xF3EDE3, 0x181614)
    static let card = adaptive(0xFFFFFF, 0x23201C)
    static let soft = adaptive(0xEDE5D8, 0x2B2622)
    static let text = adaptive(0x2A2521, 0xEDE6DA)
    static let muted = adaptive(0x6E645B, 0xA99D90)
    static let accent = adaptive(0xA93A22, 0xE0664A)
    static let line = adaptive(0xE4DACB, 0x3A342E)
    static let gold = adaptive(0xB08F55, 0xCDAE73)
    static let reportHeat = [line, adaptive(0xDCCDB3, 0x4F4436), adaptive(0xC2A77F, 0x6E5C44),
                             adaptive(0x94744A, 0x96794F), adaptive(0x5E4630, 0xC4A06A)]

    static func color(_ hex: Int) -> Color { Color(uiColor: uiColor(hex)) }

    private static func adaptive(_ light: Int, _ dark: Int) -> Color {
        Color(uiColor: UIColor { uiColor($0.userInterfaceStyle == .dark ? dark : light) })
    }

    private static func uiColor(_ hex: Int) -> UIColor {
        UIColor(red: Double((hex >> 16) & 255) / 255, green: Double((hex >> 8) & 255) / 255,
                blue: Double(hex & 255) / 255, alpha: 1)
    }
}

struct StudyHome: View {
    enum Tab: String, CaseIterable {
        case study = "学习", practice = "修行", me = "我的"
        var icon: String {
            switch self {
            case .study: return "circle"
            case .practice: return "leaf"
            case .me: return "person"
            }
        }
    }

    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.colorScheme) private var colorScheme
    @StateObject private var log = StudyLog()
    @State private var tab = Tab.study
    @State private var plan: FocusPlan?
    @State private var showPicker = false
    @State private var showFoxBook = false
    @State private var pendingWidgetFocus = false
    @State private var detailPages: [Tab: Set<UUID>] = [:]
    @State private var status: String?
    private var prefs = AppPreferences()

    var body: some View {
        GeometryReader { geometry in
            let sidebar = geometry.size.width >= 840
            let showNavigation = detailPages[tab, default: []].isEmpty
            HStack(spacing: 0) {
                if sidebar && showNavigation { sideNavigation }
                VStack(spacing: 0) {
                    ZStack {
                        layer(.study) { study }
                        layer(.practice) {
                            PracticeScreen(log: log)
                                .navigationDestination(isPresented: $showFoxBook) { FoxBookScreen(log: log) }
                        }
                        layer(.me) { SettingsScreen(log: log) }
                    }
                    .frame(maxHeight: .infinity)
                    if !sidebar && showNavigation { bottomNavigation }
                }
            }
        }
        .background(Ink.paper.ignoresSafeArea())
        .tint(Ink.text)
        .foregroundStyle(Ink.text)
        .sheet(isPresented: $showPicker) {
            FocusPicker()
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
        }
        .fullScreenCover(item: $plan) {
            FocusScreen(plan: $0, log: log, normalAppearance: colorScheme, openFoxBook: {
                tab = .practice
                showFoxBook = true
            })
        }
        .fullScreenCover(isPresented: Binding(get: { !prefs.onboarded }, set: { _ in }), onDismiss: consumePendingWidgetFocus) {
            GoalSetup(log: log, firstRun: true)
                .interactiveDismissDisabled()
        }
        .onAppear(perform: refresh)
        .onChange(of: scenePhase) { if $0 == .active { refresh() } }
        .onOpenURL { url in
            guard url == FocusWidgetSnapshot.launchURL else { return }
            tab = .study
            if !prefs.onboarded { pendingWidgetFocus = true }
            else if plan == nil { beginFocus() }
        }
        .onChange(of: log.todayMinutes) { _ in syncWidget() }
        .onChange(of: log.practice.minutes) { _ in syncWidget() }
        .onChange(of: prefs.foxName) { _ in syncWidget() }
        .onChange(of: prefs.goalHours) { _ in syncWidget() }
        .alert("学习记录", isPresented: Binding(get: { status != nil }, set: { if !$0 { status = nil } })) {
            Button("好", role: .cancel) {}
        } message: { Text(status ?? "") }
    }

    private func consumePendingWidgetFocus() {
        guard pendingWidgetFocus && prefs.onboarded else { return }
        pendingWidgetFocus = false
        if plan == nil { beginFocus() }
    }

    private func layer<Content: View>(_ destination: Tab, @ViewBuilder content: () -> Content) -> some View {
        NavigationStack { content() }
            .environment(\.setStudyDetailVisible, { page, visible in
                if visible { detailPages[destination, default: []].insert(page) }
                else { detailPages[destination, default: []].remove(page) }
            })
            .opacity(tab == destination ? 1 : 0)
            .allowsHitTesting(tab == destination)
            .accessibilityHidden(tab != destination)
    }

    private var bottomNavigation: some View {
        VStack(spacing: 0) {
            Rectangle().fill(Ink.line).frame(height: 1)
            HStack(spacing: 0) {
                ForEach(Tab.allCases, id: \.self) { destination in
                    Button { tab = destination } label: {
                        VStack(spacing: 6) {
                            Text(destination.rawValue).font(.system(size: 14, weight: tab == destination ? .bold : .regular))
                                .foregroundStyle(tab == destination ? Ink.text : Ink.muted)
                            Capsule().fill(tab == destination ? Ink.text : Color.clear).frame(width: 16, height: 2)
                        }
                        .frame(maxWidth: .infinity, minHeight: 56)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(tab == destination ? .isSelected : [])
                    .accessibilityIdentifier("tab-\(destination.rawValue)")
                }
            }
        }
        .background(Ink.paper.ignoresSafeArea(edges: .bottom))
    }

    private var sideNavigation: some View {
        VStack(spacing: 12) {
            AningFox(cushion: "none").frame(width: 48).background(Ink.soft, in: RoundedRectangle(cornerRadius: 14))
                .padding(.bottom, 20)
            ForEach(Tab.allCases, id: \.self) { destination in
                Button { tab = destination } label: {
                    VStack(spacing: 6) {
                        Image(systemName: destination.icon).font(.title3)
                        Text(destination.rawValue).font(.system(size: 14))
                    }
                    .frame(width: 72, height: 72)
                    .foregroundStyle(tab == destination ? Ink.paper : Ink.muted)
                    .background(tab == destination ? Ink.text : Ink.paper, in: RoundedRectangle(cornerRadius: 20))
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(tab == destination ? .isSelected : [])
                .accessibilityIdentifier("tab-\(destination.rawValue)")
            }
            Spacer()
            Image(systemName: "diamond").foregroundStyle(Ink.gold)
            Text("\(log.practice.stones)").font(.footnote).foregroundStyle(Ink.gold)
            Text("灵石").font(.caption).foregroundStyle(Ink.muted)
        }
        .frame(width: 104)
        .padding(.vertical, 28)
        .overlay(alignment: .trailing) { Rectangle().fill(Ink.line).frame(width: 1) }
    }

    private var study: some View {
        GeometryReader { geometry in
            ScrollView {
                Group {
                    if geometry.size.width >= 700 {
                        tabletStudy(horizontal: geometry.size.width > geometry.size.height)
                    } else {
                        VStack(alignment: .leading, spacing: 12) {
                            stats
                            if let exam = currentExam { examCard(exam) }
                            Spacer(minLength: 24)
                            startBlock
                            Spacer(minLength: 24)
                            openFox
                        }
                        .frame(maxWidth: 620)
                    }
                }
                .frame(minHeight: max(0, geometry.size.height - 44))
                .padding(.horizontal, 24)
                .padding(.vertical, 22)
                .frame(maxWidth: .infinity)
            }
            .scrollIndicators(.hidden)
        }
        .background(Ink.paper.ignoresSafeArea())
        .toolbar(.hidden, for: .navigationBar)
    }

    private var currentExam: Date? {
        guard let exam = prefs.examDate, log.calendar.startOfDay(for: exam) >= log.calendar.startOfDay(for: Date()) else { return nil }
        return exam
    }

    private var openFox: some View {
        Button { tab = .practice } label: { foxCard }
            .buttonStyle(.plain)
            .accessibilityLabel("查看阿凝的修行进度")
    }

    private func tabletStudy(horizontal: Bool) -> some View {
        let layout = horizontal ? AnyLayout(HStackLayout(alignment: .top, spacing: 20))
            : AnyLayout(VStackLayout(alignment: .leading, spacing: 20))
        let hour = log.calendar.component(.hour, from: Date())
        let greeting = hour < 5 ? "夜深了" : hour < 11 ? "早上好" : hour < 14 ? "中午好" : hour < 18 ? "下午好" : "晚上好"
        return VStack(alignment: .leading, spacing: 24) {
            HStack {
                Text("\(greeting)，接着修行吧").font(.system(size: 34, weight: .bold))
                Spacer()
                Button { prefs.noise = prefs.noise.next } label: {
                    Label(prefs.noise == .off ? "白噪音：关" : prefs.noise.title, systemImage: "waveform")
                        .font(.footnote).padding(.horizontal, 14).frame(minHeight: 44)
                        .background(Ink.soft, in: Capsule())
                }
                .buttonStyle(.plain)
            }
            layout {
                VStack(spacing: 14) {
                    stats.studyCard()
                    if let exam = currentExam { examCard(exam) }
                    openFox
                }
                VStack(spacing: 14) {
                    startBlock.padding(.vertical, 26).studyCard()
                    weekCard
                }
            }
        }
        .frame(maxWidth: 1040)
    }

    private var weekCard: some View {
        let start = log.calendar.dateInterval(of: .weekOfYear, for: Date())?.start ?? Date()
        let totals = log.dailyMinutes
        let values = (0..<7).map { offset in
            log.calendar.date(byAdding: .day, value: offset, to: start).map { totals[$0, default: 0] } ?? 0
        }
        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("这一周").font(.headline)
                Spacer()
                NavigationLink("学习报告 ›") { ReportScreen(log: log) }
                    .font(.footnote).frame(minHeight: 44)
            }
            HStack(alignment: .bottom, spacing: 8) {
                ForEach(values.indices, id: \.self) { index in
                    VStack {
                        RoundedRectangle(cornerRadius: 3).fill(values[index] == 0 ? Ink.soft : Ink.gold)
                            .frame(height: max(4, 70 * CGFloat(values[index]) / CGFloat(max(1, values.max() ?? 0))))
                        Text(["一", "二", "三", "四", "五", "六", "日"][index]).font(.caption)
                    }
                    .frame(maxWidth: .infinity)
                    .accessibilityLabel("星期\(["一", "二", "三", "四", "五", "六", "日"][index])，\(PracticeRules.duration(values[index]))")
                }
            }
        }
        .studyCard()
    }

    private var stats: some View {
        let ratio = min(1, Double(log.todayMinutes) / max(1, prefs.dailyGoal * 60))
        let day = log.calendar.dateComponents([.month, .day, .weekday], from: Date())
        let weekday = ["周日", "周一", "周二", "周三", "周四", "周五", "周六"][(day.weekday ?? 1) - 1]
        return VStack(alignment: .leading, spacing: 8) {
            Text("\(day.month ?? 1) 月 \(day.day ?? 1) 日 · \(weekday)")
                .font(.system(size: 14))
                .foregroundStyle(Ink.muted)
            Text("今天").font(.system(size: 15)).foregroundStyle(Ink.muted).padding(.top, 12)
            Text(PracticeRules.duration(log.todayMinutes))
                .font(.system(size: 40, weight: .medium))
                .monospacedDigit()
            GeometryReader { geometry in
                Capsule().fill(Ink.line).overlay(alignment: .leading) {
                    Capsule().fill(Ink.text).frame(width: geometry.size.width * ratio)
                }
            }
            .frame(height: 4)
            .accessibilityHidden(true)
            HStack {
                Text("每日目标 \(PracticeRules.duration(Int(prefs.dailyGoal * 60)))")
                Spacer()
                Text("\(Int((ratio * 100).rounded()))%").monospacedDigit()
            }
            .font(.system(size: 13))
            .foregroundStyle(Ink.muted)
        }
    }

    private func examCard(_ exam: Date) -> some View {
        let today = log.calendar.startOfDay(for: Date())
        let days = log.calendar.dateComponents([.day], from: today, to: log.calendar.startOfDay(for: exam)).day ?? 0
        let tails = PracticeRules.tails(hours: Double(log.practice.minutes) / 60, goal: prefs.goalHours)
        return VStack(alignment: .leading, spacing: 10) {
            Text("\(prefs.examName) · \(exam.formatted(.dateTime.month().day().locale(Locale(identifier: "zh_CN"))))")
                .font(.system(size: 15, weight: .medium))
            if days == 0 {
                Text("今天考试").font(.system(size: 32, weight: .medium)).foregroundStyle(Ink.accent)
            } else {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text("还有").font(.system(size: 14)).foregroundStyle(Ink.muted)
                    Text("\(days)").font(.system(size: 42, weight: .light)).monospacedDigit().foregroundStyle(Ink.accent)
                    Text("天").font(.system(size: 14)).foregroundStyle(Ink.muted)
                }
                HStack(spacing: 4) {
                    ForEach(1...9, id: \.self) { index in
                        Capsule().fill(index <= tails ? Ink.text : index == tails + 1 ? Ink.gold.opacity(0.42) : Ink.line)
                    }
                }
                .frame(height: 6)
                .accessibilityHidden(true)
            }
            Text(days == 0 ? "阿凝陪你，稳稳发挥" : log.examPace(goalHours: prefs.goalHours, days: days))
                .font(.footnote).foregroundStyle(Ink.muted)
        }
        .studyCard()
    }

    private var startBlock: some View {
        let diameter: CGFloat = currentExam == nil ? 176 : 148
        return VStack(spacing: 8) {
            Button(action: beginFocus) {
                VStack(spacing: 6) {
                    Text("开始").font(.system(size: 24, weight: .medium)).tracking(4)
                    Text(prefs.minutes == 0 ? "不限时" : "\(prefs.minutes) 分钟")
                        .font(.system(size: 13)).opacity(0.7)
                }
                .foregroundStyle(Ink.paper)
                .frame(width: diameter, height: diameter)
                .background(Ink.text, in: Circle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("startFocus")
            .accessibilityLabel("开始专注")
            Button { showPicker = true } label: {
                Label(prefs.subject, systemImage: "chevron.down")
                    .labelStyle(SubjectLabel())
                    .frame(minHeight: 44)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("选择科目和时长")
        }
        .frame(maxWidth: .infinity)
    }

    private var foxCard: some View {
        let tails = PracticeRules.tails(hours: Double(log.practice.minutes) / 60, goal: prefs.goalHours)
        let thresholds = PracticeRules.thresholds(prefs.goalHours)
        let next = tails < 9 ? max(0, Int((thresholds[tails] * 60).rounded()) - log.practice.minutes) : 0
        return HStack(spacing: 10) {
            AningFox(tails: tails, coat: prefs.coat, cushion: prefs.cushion, ornament: prefs.ornament,
                     dimmed: log.practice.dimmed, breathing: true).frame(width: 60)
            VStack(alignment: .leading, spacing: 4) {
                Text("\(prefs.foxName) · \(PracticeRules.names[tails - 1])").fontWeight(.medium)
                    Text(tails == 9 ? "已修满九尾" : "离第\(PracticeRules.names[tails])还差 \(PracticeRules.duration(next))")
                    .font(.footnote).foregroundStyle(Ink.muted)
            }
            Spacer()
            Image(systemName: "chevron.right").font(.footnote).foregroundStyle(Ink.muted)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(Ink.card, in: RoundedRectangle(cornerRadius: 20))
    }

    private func refresh() {
        do { try log.checkDecay(goalHours: prefs.goalHours) }
        catch { status = "暂时读不到学习记录。" }
        syncWidget()
    }

    private func beginFocus() {
        plan = FocusPlan(subject: prefs.subject, minutes: prefs.minutes, cameraEnabled: prefs.cameraEnabled)
    }

    private func syncWidget() {
        let tails = PracticeRules.tails(hours: Double(log.practice.minutes) / 60, goal: prefs.goalHours)
        let snapshot = FocusWidgetSnapshot(minutes: log.todayMinutes, tails: tails, name: prefs.foxName,
                                           date: log.calendar.startOfDay(for: Date()))
        if snapshot.publish() { WidgetCenter.shared.reloadTimelines(ofKind: FocusWidgetSnapshot.kind) }
    }
}

private struct SubjectLabel: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 6) {
            configuration.title
            configuration.icon.font(.caption).foregroundStyle(Ink.muted)
        }
    }
}

struct FocusPicker: View {
    @Environment(\.dismiss) private var dismiss
    @State private var showSubjectField = false
    @State private var showCustom = false
    @State private var newSubject = ""
    @State private var subjectToDelete: String?
    @State private var showMinimumSubjectNotice = false
    private var prefs = AppPreferences()
    private let durations = [25, 45, 60]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text("学什么").font(.headline)
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 71), spacing: 8)], alignment: .leading) {
                    ForEach(prefs.subjects, id: \.self) { title in
                        choice(title, selected: prefs.subject == title) { prefs.subject = title }
                            .contextMenu {
                                Button("删除科目", role: .destructive) {
                                    if prefs.subjects.count > 1 { subjectToDelete = title }
                                    else { showMinimumSubjectNotice = true }
                                }
                            }
                            .accessibilityIdentifier("subject-\(title)")
                    }
                    choice("+ 新科目", selected: false) { showSubjectField = true }
                }
                if showSubjectField {
                    HStack {
                        TextField("输入新科目", text: $newSubject)
                            .textFieldStyle(.roundedBorder)
                            .onSubmit(addSubject)
                        Button("添加", action: addSubject).frame(minHeight: 44)
                    }
                }
                Text("学多久").font(.headline)
                HStack(spacing: 10) {
                    ForEach(durations, id: \.self) { value in
                        durationTile("\(value)", detail: "分钟", selected: prefs.minutes == value) {
                            prefs.minutes = value
                            showCustom = false
                        }
                    }
                }
                HStack(spacing: 10) {
                    durationTile("自定义", detail: "\(prefs.customMinutes) 分钟", selected: prefs.minutes != 0 && !durations.contains(prefs.minutes)) {
                        prefs.minutes = prefs.customMinutes
                        showCustom = true
                    }
                    durationTile("不限时", detail: "正计时", selected: prefs.minutes == 0) {
                        prefs.minutes = 0
                        showCustom = false
                    }
                }
                if showCustom {
                    Slider(value: Binding(get: { Double(prefs.customMinutes) }, set: {
                        prefs.customMinutes = Int($0)
                        prefs.minutes = Int($0)
                    }), in: 10...120, step: 5)
                    .tint(Ink.text)
                    .accessibilityLabel("自定义时长")
                    .accessibilityValue("\(prefs.customMinutes) 分钟")
                    .accessibilityIdentifier("customFocusDuration")
                }
                Text(prefs.breakMinutes > 0 ? "每次专注后可以休息 \(prefs.breakMinutes) 分钟，可在「我的」里修改" : "专注结束后直接回到学习")
                    .font(.footnote).foregroundStyle(Ink.muted)
                Button("好了") { dismiss() }
                    .buttonStyle(StudyButton())
            }
            .padding(24)
        }
        .background(Ink.paper.ignoresSafeArea())
        .foregroundStyle(Ink.text)
        .alert("删除科目？", isPresented: Binding(get: { subjectToDelete != nil }, set: { if !$0 { subjectToDelete = nil } }),
               presenting: subjectToDelete) { name in
            Button("删除", role: .destructive) { prefs.removeSubject(name) }
            Button("取消", role: .cancel) {}
        } message: { name in Text("删除「\(name)」不会影响已有学习记录。") }
        .alert("至少保留一个科目", isPresented: $showMinimumSubjectNotice) {
            Button("好", role: .cancel) {}
        }
    }

    private func addSubject() {
        guard !newSubject.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        prefs.addSubject(newSubject)
        newSubject = ""
        showSubjectField = false
    }

    private func durationTile(_ title: String, detail: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 4) {
                Text(title).font(.system(size: 20))
                Text(detail).font(.caption)
            }
            .frame(maxWidth: .infinity, minHeight: 64)
            .foregroundStyle(selected ? Ink.paper : Ink.text)
            .background(selected ? Ink.text : Ink.card, in: RoundedRectangle(cornerRadius: 18))
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(title) \(detail)")
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func choice(_ title: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 14))
                .padding(.horizontal, 7)
                .frame(maxWidth: .infinity, minHeight: 44)
                .foregroundStyle(selected ? Ink.paper : Ink.text)
                .background(selected ? Ink.text : Ink.soft, in: Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

struct StudyButton: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .fontWeight(.medium)
            .frame(maxWidth: .infinity, minHeight: 48)
            .foregroundStyle(Ink.paper)
            .background(Ink.text.opacity(configuration.isPressed ? 0.75 : 1), in: Capsule())
    }
}

extension View {
    func studyCard() -> some View {
        self.padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Ink.card, in: RoundedRectangle(cornerRadius: 20))
    }
}
