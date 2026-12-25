import SwiftUI

struct PracticeScreen: View {
    @ObservedObject var log: StudyLog
    @ObservedObject var companion: CompanionCoordinator
    let now: Date
    private var prefs = AppPreferences()

    init(log: StudyLog, companion: CompanionCoordinator = CompanionCoordinator(), now: Date = .now) {
        self.log = log
        self.companion = companion
        self.now = now
    }

    var body: some View {
        GeometryReader { geometry in
            let tablet = geometry.size.width >= 700
            let wide = geometry.size.width >= 840 && geometry.size.width > geometry.size.height
            ScrollView {
                content(tablet: tablet, wide: wide, width: geometry.size.width)
                    .frame(maxWidth: wide ? 1136 : tablet ? 850 : 620)
                    .padding(24)
                    .frame(maxWidth: .infinity)
            }
            .scrollIndicators(.hidden)
        }
        .background(Ink.paper.ignoresSafeArea())
        .foregroundStyle(Ink.text)
        .toolbar(.hidden, for: .navigationBar)
    }

    private var hours: Double { Double(log.practice.minutes) / 60 }
    private var tails: Int { PracticeRules.tails(hours: hours, goal: prefs.goalHours) }
    private var hoursLabel: String { (floor(hours * 10) / 10).formatted() }
    private var examDays: Int? {
        prefs.examDate.flatMap {
            log.calendar.dateComponents([.day], from: log.calendar.startOfDay(for: now),
                                        to: log.calendar.startOfDay(for: $0)).day
        }.map { max(0, $0) }
    }
    private var pace: String {
        examDays.map { log.examPace(goalHours: prefs.goalHours, days: $0) } ?? "慢慢修行，不急。"
    }
    private var estimate: String {
        guard tails < 9 else { return "已修满九尾" }
        let target = "第\(PracticeRules.names[tails])"
        guard let date = PracticeRules.nextTailDate(hours: hours, goal: prefs.goalHours, dailyGoal: prefs.dailyGoal,
                                                    from: now, calendar: log.calendar) else {
            return "\(target) · 待定每日目标"
        }
        let day = log.calendar.dateComponents([.month, .day], from: date)
        return "\(target) · 预计 \(day.month ?? 1) 月 \(day.day ?? 1) 日"
    }

    @ViewBuilder private func content(tablet: Bool, wide: Bool, width: CGFloat) -> some View {
        if wide {
            let contentWidth = min(1136, width - 48)
            let sideWidth = min(452, contentWidth * 0.38)
            HStack(alignment: .top, spacing: 28) {
                tabletProgress(foxSize: min(394, contentWidth - 108 - sideWidth))
                VStack(spacing: 20) {
                    practiceTotal(horizontal: false)
                    destinations(tablet: true, wide: true)
                }.frame(width: sideWidth)
            }
        } else if tablet {
            VStack(spacing: 24) {
                tabletProgress(foxSize: 394)
                practiceTotal(horizontal: true)
                destinations(tablet: true, wide: false)
            }
        } else {
            compactPractice
        }
    }

    private func header(tablet: Bool) -> some View {
        HStack(spacing: 10) {
            Text("修行").scaledFont(tablet ? 40 : 26, weight: .bold, relativeTo: tablet ? .largeTitle : .title)
                .tracking(tablet ? 6 : 0).accessibilityAddTraits(.isHeader)
            Spacer()
            Text(examDays.map { "\(prefs.examName.isEmpty ? "考试" : prefs.examName) · 离考试 \($0) 天" } ?? "长期修行")
                .font(tablet ? .subheadline : .caption).foregroundStyle(Ink.muted)
        }
    }

    private var compactPractice: some View {
        VStack(alignment: .leading, spacing: 12) {
            header(tablet: false)
            ZStack {
                Circle().fill(Ink.soft).overlay(Circle().stroke(Ink.line, lineWidth: 1.5)).frame(width: 180)
                AningFox(tails: tails, coat: prefs.coat, cushion: prefs.cushion, ornament: prefs.ornament,
                         dimmed: log.practice.dimmed, breathing: true).frame(width: 190).offset(y: 10)
            }.frame(maxWidth: .infinity, minHeight: 200)
            VStack(spacing: 8) {
                HStack {
                    Text("\(prefs.foxName) · \(PracticeRules.names[tails - 1])").scaledFont(17, weight: .medium, relativeTo: .body)
                    Spacer()
                    Text("修为 \(hoursLabel) / \(PracticeRules.thresholds(prefs.goalHours)[min(8, tails)].formatted()) 小时")
                        .font(.caption).foregroundStyle(Ink.muted)
                }
                HStack(spacing: 0) {
                    ForEach(1...9, id: \.self) { index in
                        let size: CGFloat = index == tails + 1 ? 14 : 10
                        Circle()
                            .fill(index <= tails ? Ink.text : Ink.paper)
                            .overlay(Circle().stroke(index <= tails + 1 ? Ink.text : Ink.line, lineWidth: index == tails + 1 ? 2 : 1))
                            .frame(width: size, height: size)
                        if index < 9 {
                            Rectangle().fill(index < tails ? Ink.text : Ink.line).frame(height: 2)
                        }
                    }
                }
                .frame(height: 18)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("已修成\(PracticeRules.names[tails - 1])，\(estimate)")
                HStack {
                    Text("一尾")
                    Spacer()
                    Text(estimate)
                    Spacer()
                    Text("九尾")
                }
                .font(.caption).foregroundStyle(Ink.muted)
            }
            Text(pace)
                .font(.footnote).foregroundStyle(Ink.muted).padding(10).frame(maxWidth: .infinity, alignment: .leading)
                .background(Ink.soft, in: RoundedRectangle(cornerRadius: 12))
            destinations(tablet: false, wide: false)
        }
    }

    private func tabletProgress(foxSize: CGFloat) -> some View {
        VStack(spacing: 20) {
            header(tablet: true)
            ZStack {
                Circle().fill(Ink.paper).overlay(Circle().strokeBorder(Ink.line))
                AningFox(tails: tails, coat: prefs.coat, cushion: prefs.cushion, ornament: prefs.ornament,
                         dimmed: log.practice.dimmed, breathing: true).frame(width: foxSize)
            }
            .frame(width: foxSize + 24, height: foxSize + 24)
            HStack {
                Text("\(prefs.foxName) · \(PracticeRules.names[tails - 1])").font(.title2.bold())
                Spacer()
                Text(estimate).font(.subheadline).foregroundStyle(Ink.muted)
            }
            HStack(spacing: 6) {
                ForEach(1...9, id: \.self) { index in
                    VStack(spacing: 8) {
                        let color = index <= tails ? Ink.text : index == tails + 1 ? Ink.reportHeat[2] : Ink.line
                        Capsule().fill(color).frame(height: 8)
                        Text(PracticeRules.names[index - 1]).font(.caption).foregroundStyle(Ink.muted)
                    }.frame(maxWidth: .infinity)
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("已修成\(PracticeRules.names[tails - 1])，\(estimate)")
            .accessibilityIdentifier("practiceTabletTails")
        }
        .padding(28)
        .frame(maxWidth: .infinity)
        .background(Ink.soft, in: RoundedRectangle(cornerRadius: 32))
    }

    private func practiceTotal(horizontal: Bool) -> some View {
        let layout = horizontal ? AnyLayout(HStackLayout(spacing: 28)) : AnyLayout(VStackLayout(alignment: .leading, spacing: 16))
        let progress = min(1, hours / max(1, prefs.goalHours))
        return layout {
            VStack(alignment: .leading, spacing: 6) {
                Text("修为").font(.subheadline)
                Text("\(hoursLabel) / \(prefs.goalHours.formatted()) 小时")
                    .scaledFont(horizontal ? 30 : 38, weight: .bold, relativeTo: .largeTitle)
                    .lineLimit(1).minimumScaleFactor(0.56)
            }
            VStack(alignment: .leading, spacing: 12) {
                GeometryReader { geometry in
                    Capsule().fill(Ink.paper.opacity(0.22)).overlay(alignment: .leading) {
                        Capsule().fill(Ink.color(0xCDAE73)).frame(width: geometry.size.width * CGFloat(progress))
                    }
                }
                .frame(height: 5)
                .accessibilityLabel("总修为进度")
                .accessibilityValue("\(Int(progress * 100))%")
                Text(pace).font(.footnote)
            }.frame(maxWidth: .infinity, alignment: .leading)
        }
        .foregroundStyle(Ink.paper)
        .padding(24)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Ink.text, in: RoundedRectangle(cornerRadius: 28))
    }

    private func destinations(tablet: Bool, wide: Bool) -> some View {
        VStack(spacing: tablet ? 16 : 10) {
            HStack(spacing: tablet ? 16 : 8) {
                link("学习报告", subtitle: "今天 \(PracticeRules.duration(log.todayMinutes))",
                     icon: "chart.bar", tablet: tablet, wide: wide) { ReportScreen(log: log) }
                link("假期", subtitle: "还有 \(log.availableLeave) 天可请",
                     icon: "calendar", tablet: tablet, wide: wide) { LeaveScreen(log: log) }
            }
            HStack(spacing: tablet ? 16 : 8) {
                link("书斋商店", subtitle: "灵石 \(log.practice.stones)",
                     icon: "diamond", tablet: tablet, wide: wide) { DecorScreen(log: log, shop: true) }
                link("狐谱", subtitle: tails == 9 ? "可以出关了" : "修满后收进这里",
                     icon: "book.closed", tablet: tablet, wide: wide) { FoxBookScreen(log: log) }
            }
            link("案前同桌",
                 subtitle: companion.paired ? "与 \(companion.partnerNickname.isEmpty ? "同桌" : companion.partnerNickname) 并坐" : "邀熟人跨端共修",
                 icon: "person.2", tablet: tablet, wide: wide) {
                CompanionScreen(companion: companion, log: log)
            }
        }
    }

    private func link<Destination: View>(_ title: String, subtitle: String, icon: String, tablet: Bool, wide: Bool,
                                         @ViewBuilder destination: () -> Destination) -> some View {
        NavigationLink(destination: destination()) {
            let layout = tablet && !wide ? AnyLayout(HStackLayout(spacing: 16))
                : AnyLayout(VStackLayout(alignment: .leading, spacing: 12))
            layout {
                if tablet { Image(systemName: icon).font(.title3).accessibilityHidden(true) }
                if wide { Spacer(minLength: 8) }
                VStack(alignment: .leading, spacing: 6) {
                    Text(title).font(tablet ? .headline : .body.weight(.medium))
                    Text(subtitle).font(.footnote).foregroundStyle(Ink.muted)
                }
            }
            .frame(maxWidth: .infinity, minHeight: tablet ? 108 : 68, alignment: .leading)
            .padding(.horizontal, tablet ? 20 : 16)
            .background(Ink.card, in: RoundedRectangle(cornerRadius: tablet ? 24 : 16))
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("practice-\(title)")
    }
}

private struct StudyDetailVisibilityKey: EnvironmentKey {
    static let defaultValue: (UUID, Bool) -> Void = { _, _ in }
}

extension EnvironmentValues {
    var setStudyDetailVisible: (UUID, Bool) -> Void {
        get { self[StudyDetailVisibilityKey.self] }
        set { self[StudyDetailVisibilityKey.self] = newValue }
    }
}

struct StudyPage<Content: View, HeaderAccessory: View>: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.horizontalSizeClass) private var horizontalSize
    @Environment(\.setStudyDetailVisible) private var setDetailVisible
    @State private var pageID = UUID()
    let title: String
    let content: Content
    let detail: Bool
    let contentWidth: CGFloat
    let scrolls: Bool
    let headerAccessory: HeaderAccessory

    init(_ title: String, detail: Bool = false, contentWidth: CGFloat = 620,
         @ViewBuilder content: () -> Content) where HeaderAccessory == EmptyView {
        self.init(title, detail: detail, contentWidth: contentWidth, scrolls: true,
                  headerAccessory: { EmptyView() }, content: content)
    }

    init(_ title: String, detail: Bool, contentWidth: CGFloat, scrolls: Bool,
         @ViewBuilder headerAccessory: () -> HeaderAccessory,
         @ViewBuilder content: () -> Content) {
        self.title = title
        self.detail = detail
        self.contentWidth = contentWidth
        self.scrolls = scrolls
        self.headerAccessory = headerAccessory()
        self.content = content()
    }

    var body: some View {
        Group {
            if scrolls {
                ScrollView { page }.scrollIndicators(.hidden)
            } else {
                page.frame(maxHeight: .infinity, alignment: .top)
            }
        }
        .background(Ink.paper.ignoresSafeArea())
        .foregroundStyle(Ink.text)
        .toolbar(.hidden, for: .navigationBar)
        .onAppear { if detail { setDetailVisible(pageID, true) } }
        .onDisappear { if detail { setDetailVisible(pageID, false) } }
    }

    private var page: some View {
        VStack(alignment: .leading, spacing: scrolls ? 14 : 28) {
            HStack(spacing: 8) {
                if detail {
                    Button { dismiss() } label: {
                        HStack(spacing: 2) {
                            Image(systemName: "chevron.left")
                                .scaledFont(horizontalSize == .regular ? 17 : 20, weight: .medium, relativeTo: horizontalSize == .regular ? .body : .title3)
                            if horizontalSize != .regular {
                                Text("返回").scaledFont(15, relativeTo: .subheadline)
                            }
                        }
                        .padding(.horizontal, horizontalSize == .regular ? 0 : 6)
                        .frame(minWidth: 44, minHeight: 44)
                        .background(horizontalSize == .regular ? Ink.soft : Color.clear, in: Capsule())
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("返回")
                    .accessibilityIdentifier("studyPageBack")
                }
                Text(title).scaledFont(detail && horizontalSize == .regular ? 34 : 26, weight: .bold, relativeTo: detail && horizontalSize == .regular ? .largeTitle : .title)
                    .accessibilityAddTraits(.isHeader)
                headerAccessory
            }
            content
        }
        .frame(maxWidth: contentWidth)
        .padding(24)
        .frame(maxWidth: .infinity)
    }
}

struct FoxBookScreen: View {
    @ObservedObject var log: StudyLog
    @State private var confirm = false
    @State private var newCycle = false
    @State private var errorMessage: String?
    @State private var today = Date()
    private var prefs = AppPreferences()

    init(log: StudyLog) { self.log = log }

    private var hours: Double { Double(log.practice.minutes) / 60 }
    private var tails: Int { PracticeRules.tails(hours: hours, goal: prefs.goalHours) }
    private var canArchive: Bool {
        PracticeRules.canArchive(tails: tails, examDate: prefs.examDate, on: today, calendar: log.calendar)
    }

    var body: some View {
        GeometryReader { geometry in
            let tablet = geometry.size.width >= 700
            let wide = geometry.size.width >= 900 && geometry.size.width > geometry.size.height
            let contentWidth = min(1080, geometry.size.width - 48)
            StudyPage("狐谱", detail: true, contentWidth: wide ? 1080 : tablet ? 830 : 620) {
                if wide {
                    let panelWidth = contentWidth * 0.34
                    HStack(alignment: .top, spacing: 24) {
                        activeFox(tablet: true, wide: true, size: min(300, panelWidth - 48))
                            .frame(width: panelWidth)
                        archiveList(tablet: true, wide: true)
                    }
                } else {
                    activeFox(tablet: tablet, wide: false, size: tablet ? 260 : 120)
                    archiveList(tablet: tablet, wide: false)
                }
            }
        }
        .onAppear { today = .now }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.significantTimeChangeNotification)) { _ in
            today = .now
        }
        .navigationDestination(isPresented: $newCycle) { GoalSetup(log: log, firstRun: false, newCycle: true) }
        .alert("出关", isPresented: $confirm) {
            Button("出关", action: archive)
            Button("再想想", role: .cancel) {}
        } message: { Text("\(prefs.foxName) 会收进狐谱，修为从一尾重新开始。学习记录和假期不受影响。") }
    }

    private func activeFox(tablet: Bool, wide: Bool, size: CGFloat) -> some View {
        let horizontal = tablet && !wide
        let layout = horizontal ? AnyLayout(HStackLayout(spacing: 24)) : AnyLayout(VStackLayout(spacing: 14))
        return layout {
            AningFox(tails: tails, coat: prefs.coat, cushion: prefs.cushion, ornament: prefs.ornament)
                .frame(width: size)
            VStack(alignment: horizontal ? .leading : .center, spacing: 12) {
                Text("\(prefs.foxName) · \(PracticeRules.names[tails - 1])")
                    .scaledFont(tablet ? 28 : 22, weight: .medium, relativeTo: .title)
                Text(prefs.examDate.map { "\(prefs.examName) · \(PracticeRules.dayKey(for: $0, calendar: log.calendar))" } ?? "长期修行")
                    .font(.footnote).foregroundStyle(Ink.muted)
                let progress = (floor(hours * 10) / 10).formatted()
                Text("修为 \(progress) / \(prefs.goalHours.formatted(.number.precision(.fractionLength(0...1)))) 小时")
                    .font(.subheadline)
                if canArchive {
                    Button(tails == 9 ? "圆满出关" : "考试已过 · 出关") { confirm = true }.buttonStyle(StudyButton())
                } else {
                    Text("修满九尾或考试结束后，可以出关收入狐谱")
                        .font(.footnote).foregroundStyle(Ink.muted)
                        .multilineTextAlignment(horizontal ? .leading : .center)
                }
                if let errorMessage { Text(errorMessage).foregroundStyle(Ink.accent) }
            }
            .frame(maxWidth: .infinity, alignment: horizontal ? .leading : .center)
        }
        .padding(24)
        .frame(maxWidth: .infinity)
        .background(tablet ? Ink.soft : Ink.card, in: RoundedRectangle(cornerRadius: tablet ? 32 : 24))
    }

    private func archiveList(tablet: Bool, wide: Bool) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("已收入狐谱 · \(log.practice.chapters.count) 只").font(tablet ? .title3.bold() : .headline)
            if tablet {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 14), count: wide ? 3 : 2), spacing: 14) {
                    ForEach(log.practice.chapters) { chapter in chapterCard(chapter, tablet: true) }
                    Text("等下一只阿凝")
                        .font(.subheadline).foregroundStyle(Ink.muted).multilineTextAlignment(.center)
                        .frame(maxWidth: .infinity, minHeight: 270)
                        .overlay(RoundedRectangle(cornerRadius: 24).strokeBorder(Ink.line, style: StrokeStyle(dash: [6, 5])))
                }
            } else {
                if log.practice.chapters.isEmpty {
                    Text("狐谱还空着。开启新的修行时，这一轮的故事会收在这里。")
                        .foregroundStyle(Ink.muted).studyCard()
                }
                ForEach(log.practice.chapters) { chapter in chapterCard(chapter, tablet: false) }
            }
        }
    }

    private func chapterCard(_ chapter: FoxChapter, tablet: Bool) -> some View {
        let calendar = log.calendar
        let start = chapter.startDay ?? PracticeRules.dayKey(for: chapter.startedAt, calendar: calendar)
        let end = chapter.endDay ?? PracticeRules.dayKey(for: chapter.endedAt, calendar: calendar)
        let layout = tablet ? AnyLayout(VStackLayout(spacing: 12)) : AnyLayout(HStackLayout(spacing: 12))
        return layout {
            AningFox(tails: chapter.tails).frame(width: tablet ? 108 : 88).accessibilityHidden(true)
            VStack(alignment: tablet ? .center : .leading, spacing: 6) {
                Text("\(chapter.name) · \(PracticeRules.names[chapter.tails - 1])").font(.headline)
                Text(chapter.goal)
                Text("\(start) — \(end)").font(.caption.monospacedDigit())
                Text("修为 \(chapter.hours.formatted(.number.precision(.fractionLength(0...1)))) 小时")
                Text(chapter.tails == 9 ? "圆满" : "出关")
                    .font(.caption).foregroundStyle(Ink.accent)
                    .padding(.horizontal, 5).padding(.vertical, 2)
                    .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(Ink.accent))
            }
            .font(.subheadline)
            .multilineTextAlignment(tablet ? .center : .leading)
        }
        .padding(16)
        .frame(maxWidth: .infinity, minHeight: tablet ? 270 : nil, alignment: tablet ? .center : .leading)
        .background(Ink.card, in: RoundedRectangle(cornerRadius: 24))
        .accessibilityElement(children: .combine)
    }

    private func archive() {
        guard PracticeRules.canArchive(tails: tails, examDate: prefs.examDate, on: .now, calendar: log.calendar),
              !newCycle else { return }
        do {
            try log.archive(name: prefs.foxName, goal: prefs.examName.isEmpty ? "长期修行" : prefs.examName,
                            goalHours: prefs.goalHours)
            prefs.examName = ""
            prefs.setExamDate(nil)
            newCycle = true
        } catch { errorMessage = "暂时无法出关，请重试。" }
    }
}

struct LeaveScreen: View {
    @ObservedObject var log: StudyLog
    @State private var tomorrow = false
    @State private var days = 1
    @State private var status: String?
    @State private var confirmation: String?
    @State private var pendingCancellation: Date?
    @State private var today = Date()

    private var start: Date { log.calendar.date(byAdding: .day, value: tomorrow ? 1 : 0, to: today) ?? today }
    private var upcoming: [Date] { log.practice.leave.filter { $0 >= today }.sorted() }

    var body: some View {
        GeometryReader { geometry in
            let tablet = geometry.size.width >= 700
            let wide = geometry.size.width >= 900 && geometry.size.width > geometry.size.height
            StudyPage("假期请假", detail: true, contentWidth: wide ? 1080 : tablet ? 780 : 620) {
                if wide {
                    HStack(alignment: .top, spacing: 24) {
                        balance(tablet: true, wide: true).frame(width: min(280, (geometry.size.width - 48) * 0.26))
                        requestForm(showDates: true).frame(maxWidth: .infinity)
                        upcomingLeave.frame(maxWidth: .infinity)
                    }
                } else {
                    balance(tablet: tablet, wide: false)
                    requestForm(showDates: tablet)
                    upcomingLeave
                }
                if let confirmation { Text(confirmation).font(.footnote).foregroundStyle(Ink.muted) }
            }
        }
        .onAppear(perform: refreshLeave)
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.significantTimeChangeNotification)) { _ in
            refreshLeave()
        }
        .onChange(of: log.availableLeave) { days = max(1, min(days, $0)) }
        .alert("取消请假？", isPresented: Binding(get: { pendingCancellation != nil }, set: {
            if !$0 { pendingCancellation = nil }
        }), presenting: pendingCancellation) { day in
            Button("取消这天假期", role: .destructive) {
                do { try log.cancelLeave(day) }
                catch { status = "暂时无法取消请假，请重试。" }
            }
            Button("返回", role: .cancel) {}
        }
        .alert("假期", isPresented: Binding(get: { status != nil }, set: { if !$0 { status = nil } })) {
            Button("好", role: .cancel) {}
        } message: { Text(status ?? "") }
    }

    private func balance(tablet: Bool, wide: Bool) -> some View {
        let layout = tablet && !wide ? AnyLayout(HStackLayout(spacing: 20)) : AnyLayout(VStackLayout(alignment: .leading, spacing: 12))
        return layout {
            Text("可请假").font(.subheadline).opacity(0.75)
            Text("\(log.availableLeave) 天")
                .scaledFont(wide ? 72 : tablet ? 60 : 36, weight: tablet ? .bold : .light, relativeTo: .largeTitle)
                .monospacedDigit().lineLimit(1).minimumScaleFactor(0.6)
            Text("每学满 10 小时换 1 天假，最多存 7 天。请假那天不算断签，也不会让尾巴变暗。")
                .font(.footnote).opacity(0.75)
        }
        .foregroundStyle(tablet ? Ink.paper : Ink.text)
        .padding(22).frame(maxWidth: .infinity, alignment: .leading)
        .background(tablet ? Ink.text : Ink.card, in: RoundedRectangle(cornerRadius: 24))
    }

    private func requestForm(showDates: Bool) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("从哪天开始").font(.headline)
            HStack(spacing: 8) {
                startDay("今天", tomorrow: false)
                startDay("明天", tomorrow: true)
            }
            HStack(spacing: 10) {
                Text("请假天数")
                Spacer()
                countButton("−", label: "减少一天假期", change: -1)
                    .disabled(days <= 1).opacity(days <= 1 ? 0.4 : 1)
                Text("\(days)").font(.title3).monospacedDigit().accessibilityLabel("\(days) 天")
                countButton("+", label: "增加一天假期", change: 1)
                    .disabled(days >= log.availableLeave).opacity(days >= log.availableLeave ? 0.4 : 1)
            }
            if showDates {
                Text("这几天").font(.subheadline.bold())
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 120), spacing: 8)], alignment: .leading) {
                    ForEach(log.plannedLeave(start: start, days: days, now: today), id: \.self) { day in
                        Text(dateLabel(day, includeWeekday: true)).font(.caption)
                            .padding(8).frame(maxWidth: .infinity)
                            .background(Ink.soft, in: RoundedRectangle(cornerRadius: 10))
                    }
                }
            }
            Button(action: request) {
                Text("请 \(days) 天假").frame(minHeight: 56)
            }
            .buttonStyle(StudyButton())
            .disabled(log.availableLeave < days)
            .opacity(log.availableLeave < days ? 0.4 : 1)
        }
        .studyCard()
    }

    private func countButton(_ title: String, label: String, change: Int) -> some View {
        Button { days += change } label: {
            Text(title).font(.title3).frame(width: 44, height: 44)
                .background(Ink.soft, in: RoundedRectangle(cornerRadius: 12))
                .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Ink.controlLine))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }

    private var upcomingLeave: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("已请的假期").font(.headline)
            if upcoming.isEmpty { Text("还没有请假").font(.subheadline).foregroundStyle(Ink.muted) }
            ForEach(upcoming, id: \.self) { date in
                HStack {
                    Text(dateLabel(date, includeWeekday: true))
                    Spacer()
                    if date > today {
                        Button("取消") { pendingCancellation = date }.frame(minHeight: 44)
                            .accessibilityLabel("取消 \(dateLabel(date)) 的假期")
                    } else {
                        Text("今天").font(.subheadline).foregroundStyle(Ink.muted)
                    }
                }
            }
        }
        .studyCard()
    }

    private func refreshLeave() {
        today = log.calendar.startOfDay(for: .now)
        do { try log.refundStudiedLeave(through: today) }
        catch { status = "暂时无法刷新假期，请重试。" }
    }

    private func startDay(_ title: String, tomorrow value: Bool) -> some View {
        Button { tomorrow = value } label: {
            Text(title).frame(maxWidth: .infinity, minHeight: 44)
                .foregroundStyle(tomorrow == value ? Ink.paper : Ink.text)
                .background(tomorrow == value ? Ink.text : Ink.soft, in: RoundedRectangle(cornerRadius: 12))
                .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(tomorrow == value ? Color.clear : Ink.controlLine))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(tomorrow == value ? .isSelected : [])
    }

    private func dateLabel(_ date: Date, includeWeekday: Bool = false) -> String {
        let parts = log.calendar.dateComponents([.month, .day, .weekday], from: date)
        let day = "\(parts.month ?? 1) 月 \(parts.day ?? 1) 日"
        let weekdays = ["日", "一", "二", "三", "四", "五", "六"]
        return includeWeekday ? "\(day) · 周\(weekdays[(parts.weekday ?? 1) - 1])" : day
    }

    private func request() {
        today = log.calendar.startOfDay(for: Date())
        let preview = log.plannedLeave(start: start, days: days, now: today)
        do {
            if try log.requestLeave(start: start, days: days, now: today) {
                if let last = preview.last(where: { log.practice.leave.contains($0) }) {
                    confirmation = "已请假到 \(dateLabel(last))"
                } else {
                    confirmation = "今天已学习满 5 分钟，假期额度已退回。"
                }
            } else { status = "可用假期不足，请重新选择。" }
        } catch { status = "暂时无法请假，请重试。" }
    }
}

struct DecorScreen: View {
    @ObservedObject var log: StudyLog
    let shop: Bool
    @State private var category: DecorItem.Category
    @State private var picked: [DecorItem.Category: String]
    @State private var errorMessage: String?
    private var prefs = AppPreferences()

    init(log: StudyLog, shop: Bool, initialItem: DecorItem? = nil) {
        self.log = log
        self.shop = shop
        _category = State(initialValue: initialItem?.category ?? .coat)
        _picked = State(initialValue: initialItem.map { [$0.category: $0.key] } ?? [:])
    }

    private var tails: Int { PracticeRules.tails(hours: Double(log.practice.minutes) / 60, goal: prefs.goalHours) }
    private var unlockedTails: Int { log.unlockedTails(goalHours: prefs.goalHours) }
    private var items: [DecorItem] { DecorItem.catalog.filter { $0.category == category } }
    private var preview: DecorItem? { items.first { $0.key == previewKey(category) } ?? items.first }

    var body: some View {
        GeometryReader { geometry in
            let tablet = geometry.size.width >= 700
            let wide = geometry.size.width >= 900 && geometry.size.width > geometry.size.height
            let title = shop ? "书斋商店" : "书斋装扮"
            StudyPage(title, detail: true, contentWidth: wide ? 1080 : tablet ? 850 : 620) {
                if shop {
                    Label("\(log.practice.stones) 颗灵石", systemImage: "diamond")
                        .font(.subheadline).foregroundStyle(Ink.gold).frame(maxWidth: .infinity, alignment: .trailing)
                    let width = min(400, (geometry.size.width - 48) * 0.38)
                    let layout = wide ? AnyLayout(HStackLayout(alignment: .top, spacing: 24))
                        : AnyLayout(VStackLayout(spacing: tablet ? 24 : 14))
                    layout {
                        shopPreview(tablet: tablet, wide: wide, size: wide ? min(320, width - 48) : tablet ? 260 : 180)
                            .frame(width: wide ? width : nil)
                        itemGrid(tablet: tablet)
                    }
                } else {
                    let layout = wide ? AnyLayout(HStackLayout(alignment: .top, spacing: 24))
                        : AnyLayout(VStackLayout(spacing: tablet ? 24 : 14))
                    let width = min(430, (geometry.size.width - 48) * 0.40)
                    layout {
                        equippedPreview(size: wide ? min(340, width - 48) : tablet ? 280 : 220)
                            .frame(width: wide ? width : nil)
                        VStack(spacing: 18) {
                            ForEach(DecorItem.Category.allCases) { group in
                                decorOptions(group, tablet: tablet)
                            }
                        }
                    }
                }
            }
        }
        .alert("书斋", isPresented: Binding(get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } })) {
            Button("好", role: .cancel) {}
        } message: { Text(errorMessage ?? "") }
    }

    private func shopPreview(tablet: Bool, wide: Bool, size: CGFloat) -> some View {
        let layout = tablet && !wide ? AnyLayout(HStackLayout(spacing: 24)) : AnyLayout(VStackLayout(spacing: 14))
        return layout {
            foxPreview(size: size)
            VStack(spacing: 10) {
                if let preview {
                    Text(preview.title).scaledFont(tablet ? 28 : 20, weight: .bold, relativeTo: tablet ? .title : .title3)
                        .accessibilityIdentifier("shopPreviewTitle")
                    Text(preview.subtitle).font(.footnote).foregroundStyle(Ink.muted)
                    shopAction(preview)
                }
                Text("灵石只能靠专注获得，每专注 1 分钟得 1 颗")
                    .font(.footnote).foregroundStyle(Ink.muted).multilineTextAlignment(.center)
            }
            .frame(maxWidth: .infinity)
        }
        .padding(tablet ? 24 : 16)
        .frame(maxWidth: .infinity)
        .background(Ink.soft, in: RoundedRectangle(cornerRadius: tablet ? 32 : 24))
    }

    private func equippedPreview(size: CGFloat) -> some View {
        VStack(spacing: 12) {
            foxPreview(size: size)
            Text(DecorItem.Category.allCases.compactMap { group in
                DecorItem.catalog.first { $0.category == group && $0.key == equippedKey(group) }?.title
            }.joined(separator: " · "))
                .font(.headline)
            Text("修到更多尾巴，会解锁新的装扮").font(.footnote).foregroundStyle(Ink.muted)
        }
        .padding(24).frame(maxWidth: .infinity)
        .background(Ink.soft, in: RoundedRectangle(cornerRadius: 32))
    }

    private func foxPreview(size: CGFloat) -> some View {
        AningFox(tails: tails, coat: previewKey(.coat), cushion: previewKey(.cushion),
                 ornament: previewKey(.ornament)).frame(width: size)
    }

    private func itemGrid(tablet: Bool) -> some View {
        VStack(spacing: tablet ? 18 : 12) {
            categoryTabs
                .zIndex(1)
            let gap: CGFloat = tablet ? 14 : 8
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: gap), count: 4), spacing: gap) {
                ForEach(items) { item in itemTile(item, tablet: tablet) }
            }
        }
    }

    private func decorOptions(_ group: DecorItem.Category, tablet: Bool) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(group.rawValue).font(.headline).accessibilityAddTraits(.isHeader)
            LazyVGrid(columns: [GridItem(.adaptive(minimum: tablet ? 96 : 88), spacing: 10)], spacing: 10) {
                ForEach(DecorItem.catalog.filter { $0.category == group }) { item in
                    if isAvailable(item) {
                        Button { apply(item) } label: { decorChoice(item) }.buttonStyle(.plain)
                    } else if item.cost > 0 {
                        NavigationLink { DecorScreen(log: log, shop: true, initialItem: item) } label: {
                            decorChoice(item)
                        }.buttonStyle(.plain)
                    } else {
                        decorChoice(item).opacity(0.55)
                    }
                }
            }
        }
        .studyCard()
    }

    private func decorChoice(_ item: DecorItem) -> some View {
        let equipped = equippedKey(item.category) == item.key
        return VStack(spacing: 6) {
            Circle().fill(Ink.color(item.swatch)).overlay(Circle().strokeBorder(Ink.line)).frame(width: 32, height: 32)
            Text(item.title).font(.subheadline)
            Text(equipped ? "使用中" : isAvailable(item) ? "可使用" :
                    item.cost > 0 ? "商店兑换" : "\(PracticeRules.names[item.tails - 1])解锁")
                .font(.caption2).foregroundStyle(Ink.muted)
        }
        .padding(8)
        .frame(maxWidth: .infinity, minHeight: 96)
        .background(Ink.paper, in: RoundedRectangle(cornerRadius: 14))
        .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(equipped ? Ink.text : Ink.line))
        .accessibilityIdentifier("closet-\(item.category.rawValue)-\(item.key)")
    }

    private var categoryTabs: some View {
        HStack(spacing: 4) {
            ForEach(DecorItem.Category.allCases) { item in
                Button { category = item } label: {
                    Text(item.rawValue).fontWeight(.medium)
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .foregroundStyle(category == item ? Ink.paper : Ink.muted)
                        .background(category == item ? Ink.text : Color.clear, in: RoundedRectangle(cornerRadius: 12))
                        .contentShape(RoundedRectangle(cornerRadius: 12))
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(category == item ? .isSelected : [])
            }
        }
        .padding(4)
        .background(Ink.soft, in: RoundedRectangle(cornerRadius: 16))
    }

    private func itemTile(_ item: DecorItem, tablet: Bool) -> some View {
        let applied = equippedKey(item.category) == item.key
        let owned = isAvailable(item)
        let label = applied ? "使用中" : owned ? "已拥有" : item.cost == 0 ? "修到\(PracticeRules.names[item.tails - 1])" : "◇ \(item.cost)"
        return Button { picked[item.category] = item.key } label: {
            VStack(spacing: tablet ? 10 : 4) {
                thumbnail(item).scaleEffect(tablet ? 1.35 : 1)
                    .frame(height: tablet ? 86 : 50)
                    .allowsHitTesting(false)
                Text(item.title).scaledFont(14, weight: .medium, relativeTo: .subheadline).lineLimit(1).minimumScaleFactor(0.8)
                Text(label).font(.caption2).lineLimit(1)
                    .foregroundStyle(applied ? Ink.accent : item.cost > 0 && !owned ? Ink.gold : Ink.muted)
            }
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity, minHeight: tablet ? 156 : 92)
            .background(Ink.card, in: RoundedRectangle(cornerRadius: 17))
            .overlay(RoundedRectangle(cornerRadius: 17).strokeBorder(
                preview?.id == item.id ? Ink.text : Color.clear, lineWidth: 2))
            .contentShape(RoundedRectangle(cornerRadius: 17))
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("decor-\(item.key)")
    }

    @ViewBuilder private func thumbnail(_ item: DecorItem) -> some View {
        if item.category == .coat {
            AningFox(tails: max(4, tails), coat: item.key, cushion: "none").frame(width: 57, height: 50)
        } else if item.key == "none" {
            Image(systemName: "minus").foregroundStyle(Ink.muted).frame(height: 50)
        } else {
            Image((item.category == .cushion ? "Cushion-" : "Ornament-") + item.key)
                .resizable().frame(width: 115, height: 115)
                .offset(x: item.category == .ornament ? 32 : 0, y: -39)
                .frame(width: 58, height: 50).clipped()
                .contentShape(Rectangle())
        }
    }

    private func shopAction(_ item: DecorItem) -> some View {
        let owned = isAvailable(item)
        let label: String
        let enabled: Bool
        if equippedKey(item.category) == item.key {
            label = "正在使用"
            enabled = false
        } else if owned {
            label = "换上"
            enabled = true
        } else if item.cost == 0 {
            label = "修到\(PracticeRules.names[item.tails - 1])后可用"
            enabled = false
        } else if log.practice.stones < item.cost {
            label = "还差 \(item.cost - log.practice.stones) 颗灵石"
            enabled = false
        } else {
            label = "用 \(item.cost) 颗灵石兑换"
            enabled = true
        }
        return Button {
            if owned { apply(item) } else { purchase(item) }
        } label: {
            Text(label).fontWeight(.medium)
                .frame(maxWidth: .infinity, minHeight: 52)
                .foregroundStyle(enabled ? Ink.paper : Ink.muted)
                .background(enabled ? Ink.text : Ink.paper, in: Capsule())
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .accessibilityIdentifier("shopApply")
    }

    private func previewKey(_ category: DecorItem.Category) -> String {
        shop ? picked[category] ?? equippedKey(category) : equippedKey(category)
    }

    private func equippedKey(_ category: DecorItem.Category) -> String {
        switch category {
        case .coat: return prefs.coat
        case .cushion: return prefs.cushion
        case .ornament: return prefs.ornament
        }
    }

    private func isAvailable(_ item: DecorItem) -> Bool {
        item.cost > 0 ? log.practice.owned.contains(item.id) : unlockedTails >= item.tails
    }

    private func purchase(_ item: DecorItem) {
        do {
            if try log.purchase(item.id, cost: item.cost) { apply(item) }
            else { errorMessage = "灵石不足。" }
        } catch { errorMessage = "兑换未完成，请重试。" }
    }

    private func apply(_ item: DecorItem) {
        switch item.category {
        case .coat: prefs.coat = item.key
        case .cushion: prefs.cushion = item.key
        case .ornament: prefs.ornament = item.key
        }
    }
}
