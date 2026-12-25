import SwiftUI
import WidgetKit

@main
struct NingShenApp: App {
    init() {
        #if DEBUG
        if ProcessInfo.processInfo.environment["NINGSHEN_UI_RESET_ONBOARDING"] == "1" {
            UserDefaults.standard.removeObject(forKey: "onboarded")
        }
        #endif
    }

    var body: some Scene {
        WindowGroup {
            #if DEBUG || NINGSHEN_USB_CAMERA_TEST
            if DeviceCameraCheck.requested { CameraCheckScreen() }
            else { StudyHome() }
            #else
            StudyHome()
            #endif
        }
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
    // Outlines for interactive controls: >= 3:1 against paper, card and soft.
    static let controlLine = adaptive(0x7F7362, 0x82786A)
    // Light gold is a text color: at least 4.5:1 on paper, card and soft (locked by tests).
    static let gold = adaptive(0x7E5E2E, 0xCDAE73)
    // Level 3 keeps its caption text readable in both appearances (>= 4.5:1).
    static let reportHeat = [line, adaptive(0xDCCDB3, 0x4F4436), adaptive(0xC2A77F, 0x6E5C44),
                             adaptive(0x7E5E2E, 0x9C7F52), adaptive(0x5E4630, 0xC4A06A)]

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
            case .study: return "book"
            case .practice: return "leaf"
            case .me: return "person"
            }
        }
    }

    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.colorScheme) private var colorScheme
    @ScaledMetric(relativeTo: .title) private var startDiameter: CGFloat = 176
    @ScaledMetric(relativeTo: .title) private var denseStartDiameter: CGFloat = 148
    @StateObject private var log = StudyLog()
    @StateObject private var companion = CompanionCoordinator()
    @State private var tab = Tab.study
    @State private var plan: FocusPlan?
    @State private var showPicker = false
    @State private var showFoxBook = false
    @State private var showCompanion = false
    @State private var pendingWidgetFocus = false
    @State private var homeDate = Date()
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
                            PracticeScreen(log: log, companion: companion, now: homeDate)
                                .navigationDestination(isPresented: $showFoxBook) { FoxBookScreen(log: log) }
                                .navigationDestination(isPresented: $showCompanion) { CompanionScreen(companion: companion, log: log) }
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
        .overlay(alignment: .topTrailing) { widgetLinkTestButton("widgetLinkFromApp") }
        .allowsHitTesting(plan == nil)
        .accessibilityHidden(plan != nil)
        .sheet(isPresented: $showPicker, onDismiss: consumePendingWidgetFocus) {
            FocusPicker()
                .overlay(alignment: .topTrailing) { widgetLinkTestButton("widgetLinkFromPicker") }
                .presentationDetents([.fraction(0.9)])
                .presentationDragIndicator(.visible)
        }
        .fullScreenCover(item: $plan) {
            FocusScreen(plan: $0, log: log, companion: companion, normalAppearance: colorScheme, openFoxBook: {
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
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.significantTimeChangeNotification)) { _ in
            refresh()
        }
        .onOpenURL(perform: handleWidgetURL)
        .onChange(of: prefs.onboarded) { onboarded in
            if !onboarded {
                showFoxBook = false
                tab = .study
            }
        }
        .onChange(of: log.todayMinutes) { _ in syncWidget() }
        .onChange(of: log.practice.minutes) { _ in syncWidget() }
        .onChange(of: prefs.foxName) { _ in syncWidget() }
        .onChange(of: prefs.goalHours) { _ in syncWidget() }
        .onChange(of: companion.paired) { _ in syncWidget() }
        .onChange(of: companion.partnerUpdatedAtMs) { _ in syncWidget() }
        .alert("学习记录", isPresented: Binding(get: { status != nil }, set: { if !$0 { status = nil } })) {
            Button("好", role: .cancel) {}
        } message: { Text(status ?? "") }
    }

    private func handleWidgetURL(_ url: URL) {
        let companionLink = CompanionProtocol.parseDeepLink(url)
        if companionLink.isCompanion {
            if let code = companionLink.inviteCode {
                companion.pendingInviteCode = code
            }
            tab = .practice
            showCompanion = true
            return
        }
        guard url == FocusWidgetSnapshot.launchURL, plan == nil, !pendingWidgetFocus else { return }
        pendingWidgetFocus = true
        if showPicker { showPicker = false }
        else { consumePendingWidgetFocus() }
    }

    private func consumePendingWidgetFocus() {
        guard pendingWidgetFocus, prefs.onboarded, !showPicker else { return }
        pendingWidgetFocus = false
        if plan == nil { beginFocus() }
    }

    @ViewBuilder private func widgetLinkTestButton(_ identifier: String) -> some View {
        #if DEBUG
        if ProcessInfo.processInfo.environment["NINGSHEN_UI_TEST_WIDGET_LINK"] == "1",
           let url = FocusWidgetSnapshot.launchURL {
            Button("模拟桌面小组件") { handleWidgetURL(url) }
                .padding(12)
                .background(Ink.card, in: Capsule())
                .accessibilityIdentifier(identifier)
        }
        #endif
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
                            Image(systemName: destination.icon)
                                .scaledFont(15, relativeTo: .footnote)
                                .accessibilityHidden(true)
                            Text(destination.rawValue).scaledFont(14, weight: tab == destination ? .bold : .regular, relativeTo: .footnote)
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
                        Text(destination.rawValue).scaledFont(14, relativeTo: .footnote)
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
                            companionCapsule
                            stats(tablet: false)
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
        guard !prefs.examName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              let exam = prefs.examDate,
              log.calendar.startOfDay(for: exam) >= log.calendar.startOfDay(for: homeDate) else { return nil }
        return exam
    }

    private var openFox: some View {
        Button { tab = .practice } label: { foxCard }
            .buttonStyle(.plain)
            .accessibilityLabel("查看阿凝的修行进度")
    }

    private func tabletStudy(horizontal: Bool) -> some View {
        let layout = horizontal ? AnyLayout(HStackLayout(alignment: .top, spacing: 24))
            : AnyLayout(VStackLayout(alignment: .leading, spacing: 20))
        return layout {
            tabletFocusPanel(horizontal: horizontal)
                .frame(maxWidth: horizontal ? 680 : .infinity)
            if horizontal {
                VStack(spacing: 20) {
                    tabletStats
                    tabletGoal
                    weekCard
                }.frame(minWidth: 230, maxWidth: 360)
            } else {
                HStack(alignment: .top, spacing: 20) {
                    tabletStats
                    tabletGoal
                }
                weekCard
            }
        }
        .frame(maxWidth: 1080)
    }

    private func tabletFocusPanel(horizontal: Bool) -> some View {
        let hour = log.calendar.component(.hour, from: homeDate)
        let greeting = hour < 5 ? "夜深了" : hour < 11 ? "早上好" : hour < 14 ? "中午好" : hour < 18 ? "下午好" : "晚上好"
        let tails = PracticeRules.tails(hours: Double(log.practice.minutes) / 60, goal: prefs.goalHours)
        let foxSize: CGFloat = horizontal ? 254 : 272
        return VStack(alignment: .leading, spacing: 24) {
            HStack {
                VStack(alignment: .leading, spacing: 6) {
                    Text(homeDateLabel)
                        .scaledFont(15, relativeTo: .subheadline).tracking(1).foregroundStyle(Ink.muted)
                    Text("\(greeting)，接着修行吧")
                        .scaledFont(34, weight: .bold, relativeTo: .largeTitle).minimumScaleFactor(0.65)
                }
                Spacer()
                Button { tab = .practice; showCompanion = true } label: {
                    Text(companion.capsuleText)
                        .font(.caption)
                        .lineLimit(1)
                        .padding(.horizontal, 12)
                        .frame(minHeight: 36)
                        .background(Ink.soft, in: Capsule())
                }
                .buttonStyle(.plain)
                Button { prefs.noise = prefs.noise.next } label: {
                    Label(prefs.noise == .off ? "白噪音：关" : prefs.noise.title, systemImage: "waveform")
                        .font(.footnote).padding(.horizontal, 14).frame(minHeight: 44)
                        .background(Ink.soft, in: Capsule())
                }
                .buttonStyle(.plain)
            }
            Button { tab = .practice } label: {
                VStack(spacing: 14) {
                    ZStack {
                        Circle().fill(Ink.paper).overlay(Circle().strokeBorder(Ink.line))
                        AningFox(tails: tails, coat: prefs.coat, cushion: prefs.cushion, ornament: prefs.ornament,
                                 dimmed: log.practice.dimmed, breathing: true).frame(width: foxSize)
                    }
                    .frame(width: foxSize + 28, height: foxSize + 28)
                    Text("\(prefs.foxName) · \(PracticeRules.names[tails - 1])　\(nextTailLabel(tails))")
                        .font(.subheadline).foregroundStyle(Ink.muted)
                }
                .frame(maxWidth: .infinity)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("查看阿凝的修行进度")
            FocusPicker(start: beginFocus, roundStart: horizontal)
        }
        .padding(24)
        .background(Ink.soft, in: RoundedRectangle(cornerRadius: 32))
    }

    @ViewBuilder private var tabletGoal: some View {
        if let exam = currentExam {
            examCard(exam, tablet: true)
        } else {
            let tails = PracticeRules.tails(hours: Double(log.practice.minutes) / 60, goal: prefs.goalHours)
            VStack(alignment: .leading, spacing: 12) {
                Text(prefs.examName.isEmpty ? "长期修行，慢慢来" : "考试已结束，接着修行吧")
                    .font(.headline)
                HStack(spacing: 5) {
                    ForEach(1...9, id: \.self) { tail in
                        Capsule().fill(tail <= tails ? Ink.text : Ink.line).frame(height: 6)
                    }
                }
                .accessibilityHidden(true)
                Text(nextTailLabel(tails)).font(.footnote).foregroundStyle(Ink.muted)
            }
            .studyCard()
        }
    }

    private var weekCard: some View {
        let calendar = log.calendar
        let start = calendar.dateInterval(of: .weekOfYear, for: homeDate)?.start ?? homeDate
        let todayIndex = (calendar.component(.weekday, from: homeDate) + 5) % 7
        let weekdays = ["一", "二", "三", "四", "五", "六", "日"]
        let goalMinutes = prefs.dailyGoal * 60
        let totals = log.dailyMinutes
        let values = (0..<7).map { offset in
            calendar.date(byAdding: .day, value: offset, to: start).map { totals[$0, default: 0] } ?? 0
        }
        let chartScale = max(60, goalMinutes, Double(values.max() ?? 0))
        return VStack(alignment: .leading, spacing: 16) {
            HStack {
                Text("这一周").scaledFont(15, weight: .bold, relativeTo: .subheadline)
                Spacer()
                NavigationLink("学习报告 ›") { ReportScreen(log: log) }
                    .scaledFont(13, relativeTo: .footnote).foregroundStyle(Ink.muted)
                    .frame(minHeight: 44).contentShape(Rectangle())
            }
            if log.loadFailed {
                Text("暂时读不到学习记录").scaledFont(13, relativeTo: .footnote).foregroundStyle(Ink.muted)
            } else {
                HStack(alignment: .bottom, spacing: 8) {
                    ForEach(values.indices, id: \.self) { index in
                        let minutes = values[index]
                        let height = minutes > 0 ? max(2, 140 * Double(minutes) / chartScale) : 0
                        let color = index == todayIndex ? Ink.text
                            : Double(minutes) >= goalMinutes ? Ink.reportHeat[3] : Ink.reportHeat[1]
                        VStack(spacing: 8) {
                            RoundedRectangle(cornerRadius: 8).fill(color)
                                .frame(maxWidth: 30)
                                .frame(height: CGFloat(height))
                            Text(weekdays[index]).scaledFont(12, relativeTo: .caption)
                                .foregroundStyle(index == todayIndex ? Ink.text : Ink.muted)
                        }
                        .frame(maxWidth: .infinity)
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel("星期\(weekdays[index])，\(PracticeRules.duration(minutes))")
                    }
                }
                .frame(height: 170, alignment: .bottom)
            }
        }
        .padding(.horizontal, 30)
        .padding(.top, 20)
        .padding(.bottom, 24)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Ink.card, in: RoundedRectangle(cornerRadius: 28))
    }

    private var homeDateLabel: String {
        let day = log.calendar.dateComponents([.month, .day, .weekday], from: homeDate)
        let weekday = ["周日", "周一", "周二", "周三", "周四", "周五", "周六"][(day.weekday ?? 1) - 1]
        return "\(day.month ?? 1) 月 \(day.day ?? 1) 日 · \(weekday)"
    }

    private var tabletStats: some View {
        stats(tablet: true)
            .padding(.horizontal, 30)
            .padding(.vertical, 28)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Ink.card, in: RoundedRectangle(cornerRadius: 28))
    }

    private func stats(tablet: Bool) -> some View {
        let ratio = min(1, Double(log.todayMinutes) / max(1, prefs.dailyGoal * 60))
        return VStack(alignment: .leading, spacing: tablet ? 14 : 8) {
            if !tablet {
                Text(homeDateLabel).scaledFont(14, relativeTo: .footnote).foregroundStyle(Ink.muted)
            }
            Text(tablet ? "今天已专注" : "今天")
                .scaledFont(tablet ? 14 : 15, relativeTo: .subheadline)
                .foregroundStyle(Ink.muted)
                .padding(.top, tablet ? 0 : 12)
            Text(PracticeRules.duration(log.todayMinutes))
                .scaledFont(tablet ? 54 : 40, weight: tablet ? .bold : .medium, relativeTo: .largeTitle)
                .minimumScaleFactor(tablet ? 0.6 : 1).lineLimit(tablet ? 1 : nil)
                .monospacedDigit()
            GeometryReader { geometry in
                Capsule().fill(tablet ? Ink.soft : Ink.line).overlay(alignment: .leading) {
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
            .scaledFont(13, relativeTo: .footnote)
            .foregroundStyle(Ink.muted)
        }
    }

    private func examCard(_ exam: Date, tablet: Bool = false) -> some View {
        let calendar = log.calendar
        let today = calendar.startOfDay(for: homeDate)
        let days = calendar.dateComponents([.day], from: today, to: calendar.startOfDay(for: exam)).day ?? 0
        let dateLabel = "\(calendar.component(.month, from: exam))月\(calendar.component(.day, from: exam))日"
        let tails = PracticeRules.tails(hours: Double(log.practice.minutes) / 60, goal: prefs.goalHours)
        let nextTailColor = tablet ? Ink.reportHeat[2] : Ink.gold.opacity(0.5)
        return VStack(alignment: .leading, spacing: tablet ? 14 : 6) {
            if tablet {
                HStack {
                    Text(prefs.examName).scaledFont(15, weight: .bold, relativeTo: .subheadline)
                    Spacer()
                    Text(PracticeRules.dayKey(for: exam, calendar: calendar))
                        .scaledFont(13, relativeTo: .footnote).foregroundStyle(Ink.muted)
                }
            } else {
                Text("\(prefs.examName) · \(dateLabel)").scaledFont(15, weight: .medium, relativeTo: .subheadline)
            }
            if days == 0 {
                Text("今天考试")
                    .scaledFont(tablet ? 36 : 28, weight: tablet ? .bold : .medium, relativeTo: tablet ? .largeTitle : .title)
                    .foregroundStyle(Ink.accent)
                Text("阿凝陪你，稳稳发挥").scaledFont(13, relativeTo: .footnote).foregroundStyle(Ink.muted)
            } else {
                HStack(alignment: .firstTextBaseline, spacing: tablet ? 10 : 8) {
                    Text("还有").scaledFont(tablet ? 15 : 14, relativeTo: .subheadline).foregroundStyle(Ink.muted)
                    Text("\(days)")
                        .scaledFont(tablet ? 56 : 40, weight: tablet ? .bold : .light, relativeTo: .largeTitle)
                        .monospacedDigit().foregroundStyle(Ink.accent)
                    Text("天").scaledFont(tablet ? 15 : 14, relativeTo: .subheadline).foregroundStyle(Ink.muted)
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("还有 \(days) 天")
            }
            HStack(spacing: tablet ? 5 : 4) {
                ForEach(0..<9) { index in
                    Capsule().fill(index < tails ? Ink.text : index == tails ? nextTailColor : Ink.line)
                }
            }
            .frame(height: 6)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("当前\(PracticeRules.names[tails - 1])")
            .accessibilityIdentifier("examTailProgress")
            if days > 0 {
                Text(log.examPace(goalHours: prefs.goalHours, days: days))
                    .scaledFont(13, relativeTo: .footnote).foregroundStyle(Ink.muted)
            }
        }
        .padding(.horizontal, tablet ? 30 : 20)
        .padding(.vertical, tablet ? 28 : 16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Ink.card, in: RoundedRectangle(cornerRadius: tablet ? 28 : 24))
    }

    private var startBlock: some View {
        let diameter: CGFloat = min(currentExam == nil ? startDiameter : denseStartDiameter, 280)
        return VStack(spacing: 8) {
            Button(action: beginFocus) {
                VStack(spacing: 6) {
                    Text("开始").scaledFont(24, weight: .medium, relativeTo: .title2).tracking(4)
                    Text(durationChoiceLabel)
                        .scaledFont(13, relativeTo: .footnote).opacity(0.7)
                }
                .foregroundStyle(Ink.paper)
                .frame(width: diameter, height: diameter)
                .background(Ink.text, in: Circle())
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("startFocus")
            .accessibilityLabel("开始专注，\(startChoiceValue)")
            Button { showPicker = true } label: {
                Label(prefs.subject, systemImage: "chevron.down")
                    .labelStyle(SubjectLabel())
                    .frame(minHeight: 44)
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("focusPicker")
            .accessibilityLabel("科目和时长，\(startChoiceValue)")
            .accessibilityHint("双击更改科目和时长")
        }
        .frame(maxWidth: .infinity)
    }

    private var durationChoiceLabel: String { prefs.minutes == 0 ? "不限时" : "\(prefs.minutes) 分钟" }
    private var startChoiceValue: String { "\(prefs.subject)，\(durationChoiceLabel)" }

    private var foxCard: some View {
        let tails = PracticeRules.tails(hours: Double(log.practice.minutes) / 60, goal: prefs.goalHours)
        return HStack(spacing: 10) {
            AningFox(tails: tails, coat: prefs.coat, cushion: prefs.cushion, ornament: prefs.ornament,
                     dimmed: log.practice.dimmed, breathing: true).frame(width: 60)
            VStack(alignment: .leading, spacing: 4) {
                Text("\(prefs.foxName) · \(PracticeRules.names[tails - 1])").fontWeight(.medium)
                Text(nextTailLabel(tails))
                    .font(.footnote).foregroundStyle(Ink.muted)
            }
            Spacer()
            Image(systemName: "chevron.right").font(.footnote).foregroundStyle(Ink.muted)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(Ink.card, in: RoundedRectangle(cornerRadius: 20))
    }

    private func nextTailLabel(_ tails: Int) -> String {
        guard tails < 9 else { return "已修满九尾" }
        let threshold = PracticeRules.thresholds(prefs.goalHours)[tails]
        let next = max(0, Int((threshold * 60).rounded()) - log.practice.minutes)
        return "离第\(PracticeRules.names[tails])还差 \(PracticeRules.duration(next))"
    }

    private var companionCapsule: some View {
        Button {
            tab = .practice
            showCompanion = true
        } label: {
            HStack(spacing: 6) {
                Text(companion.capsuleText)
                    .font(.caption)
                    .lineLimit(1)
                Image(systemName: "chevron.right")
                    .font(.caption2)
                    .foregroundStyle(Ink.muted)
            }
            .padding(.horizontal, 12)
            .frame(minHeight: 34)
            .background(Ink.soft, in: Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("homeCompanionCapsule")
    }

    private func refresh() {
        homeDate = .now
        prefs.migrateExamDate()
        do {
            try log.refundStudiedLeave(through: homeDate)
            try log.checkDecay(goalHours: prefs.goalHours, now: homeDate)
        } catch { status = "暂时读不到学习记录。" }
        if companion.isLoggedIn {
            Task { await companion.refresh() }
        }
        syncWidget()
    }

    private func beginFocus() {
        plan = FocusPlan(subject: prefs.subject, minutes: prefs.minutes, cameraEnabled: prefs.cameraEnabled)
    }

    private func syncWidget() {
        let tails = PracticeRules.tails(hours: Double(log.practice.minutes) / 60, goal: prefs.goalHours)
        let calendar = log.calendar
        let today = calendar.startOfDay(for: .now)
        let snapshot = FocusWidgetSnapshot(
            minutes: log.todayMinutes,
            tails: tails,
            name: prefs.foxName,
            date: today,
            studyDay: calendar.dateComponents([.year, .month, .day], from: today),
            companion: companion.widgetSnapshot
        )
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
    private enum DeletionPrompt {
        case subject(String)
        case minimum

        var title: String {
            switch self {
            case .subject: return "删除科目？"
            case .minimum: return "至少保留一个科目"
            }
        }
    }

    private let start: (() -> Void)?
    private let roundStart: Bool
    @Environment(\.dismiss) private var dismiss
    @State private var showSubjectField = false
    @State private var showCustom = false
    @State private var newSubject = ""
    @State private var deletionPrompt: DeletionPrompt?
    private var prefs = AppPreferences()
    private let durations = [25, 45, 60]

    init(start: (() -> Void)? = nil, roundStart: Bool = false) {
        self.start = start
        self.roundStart = roundStart
    }

    var body: some View {
        Group {
            if let start {
                let layout = roundStart ? AnyLayout(HStackLayout(spacing: 20))
                    : AnyLayout(VStackLayout(spacing: 16))
                layout {
                    fields
                    inlineStart(start)
                }
                .padding(20)
                .background(Ink.paper, in: RoundedRectangle(cornerRadius: 28))
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 20) {
                        fields
                        Text(prefs.breakMinutes > 0 ? "每次专注后可以休息 \(prefs.breakMinutes) 分钟，可在「我的」里修改" : "专注后不安排休息，可在「我的」里修改")
                            .font(.footnote).foregroundStyle(Ink.muted)
                        Button { dismiss() } label: {
                            Text("好了").frame(minHeight: 56)
                        }.buttonStyle(StudyButton())
                    }
                    .padding(24)
                }
                .scrollIndicators(.hidden)
                .background(Ink.paper.ignoresSafeArea())
            }
        }
        .foregroundStyle(Ink.text)
        .alert(deletionPrompt?.title ?? "", isPresented: Binding(get: { deletionPrompt != nil }, set: { if !$0 { deletionPrompt = nil } }),
               presenting: deletionPrompt) { prompt in
            switch prompt {
            case .subject(let name):
                Button("删除", role: .destructive) { prefs.removeSubject(name) }
                Button("取消", role: .cancel) {}
            case .minimum:
                Button("好", role: .cancel) {}
            }
        } message: { prompt in
            if case .subject(let name) = prompt {
                Text("删除「\(name)」不会影响已有学习记录。")
            }
        }
    }

    private var fields: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("学什么").font(.headline)
            FocusChoiceLayout(spacing: 8) {
                ForEach(prefs.subjects, id: \.self) { title in
                    choice(title, selected: prefs.subject == title, adding: false) { prefs.subject = title }
                        .contextMenu {
                            Button("删除科目", role: .destructive) {
                                deletionPrompt = prefs.subjects.count > 1 ? .subject(title) : .minimum
                            }
                        }
                        .accessibilityIdentifier("subject-\(title)")
                }
                choice("+ 新科目", selected: false, adding: true) {
                    showSubjectField = start == nil || !showSubjectField
                }
            }
            if showSubjectField {
                HStack {
                    TextField("输入新科目", text: $newSubject)
                        .padding(.horizontal, 12).frame(minHeight: 44)
                        .background(Ink.card, in: RoundedRectangle(cornerRadius: 10))
                        .submitLabel(.done)
                        .onChange(of: newSubject) { if $0.count > 12 { newSubject = String($0.prefix(12)) } }
                        .onSubmit(addSubject)
                    Button(action: addSubject) {
                        Text("添加").padding(.horizontal, 14).frame(minWidth: 44, minHeight: 44)
                            .foregroundStyle(Ink.paper)
                            .background(Ink.text, in: Capsule())
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
            Text("学多久").font(.headline)
            if start != nil {
                FocusChoiceLayout(spacing: 10) {
                    presetDurations
                    customDuration
                    unlimitedDuration
                }
            } else {
                HStack(spacing: 10) { presetDurations }
                HStack(spacing: 10) {
                    customDuration
                    unlimitedDuration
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
        }
    }

    private var presetDurations: some View {
        ForEach(durations, id: \.self) { value in
            durationTile("\(value)", detail: "分钟", inlineTitle: "\(value) 分", selected: prefs.minutes == value) {
                prefs.minutes = value
                showCustom = false
            }
        }
    }

    private var customDuration: some View {
        durationTile("自定义", detail: "\(prefs.customMinutes) 分钟", inlineTitle: "自定义 \(prefs.customMinutes)",
                     selected: prefs.minutes != 0 && !durations.contains(prefs.minutes)) {
            prefs.minutes = prefs.customMinutes
            showCustom = start == nil || !showCustom
        }
    }

    private var unlimitedDuration: some View {
        durationTile("不限时", detail: "正计时", inlineTitle: "不限时", selected: prefs.minutes == 0) {
            prefs.minutes = 0
            showCustom = false
        }
    }

    private func inlineStart(_ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            if roundStart {
                VStack(spacing: 4) {
                    Text("开始").scaledFont(30, weight: .bold, relativeTo: .title).tracking(6)
                    Text(prefs.minutes == 0 ? "正计时" : "\(prefs.minutes) 分钟").font(.footnote).opacity(0.72)
                }
                .frame(width: 140, height: 140)
                .background(Ink.text, in: Circle())
                .contentShape(Rectangle())
            } else {
                Text(prefs.minutes == 0 ? "开始 · 不限时" : "开始 · \(prefs.minutes) 分钟")
                    .font(.title2)
                    .frame(maxWidth: .infinity, minHeight: 64)
                    .background(Ink.text, in: Capsule())
                    .contentShape(Capsule())
            }
        }
        .buttonStyle(.plain)
        .foregroundStyle(Ink.paper)
        .accessibilityLabel("开始专注，\(startChoiceValue)")
        .accessibilityIdentifier("startFocus")
    }

    private var startChoiceValue: String {
        "\(prefs.subject)，\(prefs.minutes == 0 ? "不限时" : "\(prefs.minutes) 分钟")"
    }

    private func addSubject() {
        guard !newSubject.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        prefs.addSubject(newSubject)
        newSubject = ""
        showSubjectField = false
    }

    private func durationTile(_ title: String, detail: String, inlineTitle: String, selected: Bool,
                              action: @escaping () -> Void) -> some View {
        Button(action: action) {
            if start != nil {
                Text(inlineTitle)
                    .font(.subheadline)
                    .padding(.horizontal, 14)
                    .frame(minHeight: 44)
                    .foregroundStyle(selected ? Ink.paper : Ink.text)
                    .background(selected ? Ink.text : Ink.card, in: Capsule())
                    .overlay(Capsule().strokeBorder(selected ? Color.clear : Ink.controlLine))
            } else {
                VStack(spacing: 4) {
                    Text(title).scaledFont(20, relativeTo: .title3)
                    Text(detail).font(.caption)
                }
                .frame(maxWidth: .infinity, minHeight: 64)
                .foregroundStyle(selected ? Ink.paper : Ink.text)
                .background(selected ? Ink.text : Ink.card, in: RoundedRectangle(cornerRadius: 18))
                .overlay(RoundedRectangle(cornerRadius: 18).strokeBorder(selected ? Color.clear : Ink.controlLine))
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(title) \(detail)")
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func choice(_ title: String, selected: Bool, adding: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .scaledFont(14, relativeTo: .subheadline)
                .padding(.horizontal, adding ? 16 : 20)
                .frame(minHeight: 44)
                .foregroundStyle(selected ? Ink.paper : adding ? Ink.muted : Ink.text)
                .background(selected ? Ink.text : Ink.card, in: Capsule())
                .overlay {
                    if start != nil && !selected {
                        Capsule().strokeBorder(Ink.controlLine, style: StrokeStyle(dash: adding ? [5, 4] : []))
                    }
                }
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

private struct FocusChoiceLayout: Layout {
    let spacing: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        arrangement(for: subviews, width: proposal.width ?? .infinity).size
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let frames = arrangement(for: subviews, width: bounds.width).frames
        for (view, frame) in zip(subviews, frames) {
            view.place(at: CGPoint(x: bounds.minX + frame.minX, y: bounds.minY + frame.minY),
                       anchor: .topLeading, proposal: ProposedViewSize(frame.size))
        }
    }

    private func arrangement(for subviews: Subviews, width: CGFloat) -> (size: CGSize, frames: [CGRect]) {
        var frames: [CGRect] = []
        var nextX: CGFloat = 0
        var rowY: CGFloat = 0
        var rowHeight: CGFloat = 0
        var occupiedWidth: CGFloat = 0
        for view in subviews {
            let ideal = view.sizeThatFits(.unspecified)
            let size = ideal.width <= width ? ideal : view.sizeThatFits(ProposedViewSize(width: width, height: nil))
            if nextX > 0 && nextX + size.width > width {
                nextX = 0
                rowY += rowHeight + spacing
                rowHeight = 0
            }
            frames.append(CGRect(origin: CGPoint(x: nextX, y: rowY), size: size))
            occupiedWidth = max(occupiedWidth, nextX + size.width)
            nextX += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
        return (CGSize(width: width.isFinite ? width : occupiedWidth, height: rowY + rowHeight), frames)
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
    func studyCard(horizontal: CGFloat = 16) -> some View {
        self.padding(.horizontal, horizontal)
            .padding(.vertical, 16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Ink.card, in: RoundedRectangle(cornerRadius: 20))
    }
}
