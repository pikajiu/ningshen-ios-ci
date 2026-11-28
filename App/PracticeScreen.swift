import SwiftUI

struct PracticeScreen: View {
    @ObservedObject var log: StudyLog
    private var prefs = AppPreferences()

    init(log: StudyLog) { self.log = log }

    var body: some View {
        let hours = Double(log.practice.minutes) / 60
        let tails = PracticeRules.tails(hours: hours, goal: prefs.goalHours)
        let thresholds = PracticeRules.thresholds(prefs.goalHours)
        let next = tails < 9 ? thresholds[tails] : prefs.goalHours
        let days = prefs.examDate.flatMap {
            log.calendar.dateComponents([.day], from: log.calendar.startOfDay(for: Date()),
                                         to: log.calendar.startOfDay(for: $0)).day
        }
        let nextTailDays = Int(ceil(max(0, next - hours) / max(0.5, prefs.dailyGoal)))
        let nextTailDate = log.calendar.date(byAdding: .day, value: nextTailDays, to: .now) ?? .now
        let estimate = "第\(PracticeRules.names[min(8, tails)]) · 预计 \(nextTailDate.formatted(.dateTime.month().day().locale(Locale(identifier: "zh_CN"))))"
        return StudyPage("修行") {
            HStack {
                Spacer()
                Text(days.map { "\(prefs.examName) · 离考试 \(max(0, $0)) 天" } ?? "长期修行")
                    .font(.caption).foregroundStyle(Ink.muted)
            }
            ZStack {
                Circle().fill(Ink.soft).overlay(Circle().stroke(Ink.line, lineWidth: 1.5)).frame(width: 180)
                AningFox(tails: tails, coat: prefs.coat, cushion: prefs.cushion, ornament: prefs.ornament,
                         dimmed: log.practice.dimmed, breathing: true).frame(width: 190).offset(y: 10)
            }.frame(maxWidth: .infinity, minHeight: 200)
            VStack(spacing: 8) {
                HStack {
                    Text("\(prefs.foxName) · \(PracticeRules.names[tails - 1])").font(.system(size: 17, weight: .medium))
                    Spacer()
                    Text("修为 \((floor(hours * 10) / 10).formatted()) / \(next.formatted()) 小时")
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
                .frame(height: 18).accessibilityHidden(true)
                HStack {
                    Text("一尾")
                    Spacer()
                    Text(tails == 9 ? "已修满九尾" : estimate)
                    Spacer()
                    Text("九尾")
                }
                .font(.caption).foregroundStyle(Ink.muted)
            }
            Text(days.map { log.examPace(goalHours: prefs.goalHours, days: max(0, $0)) } ?? "慢慢修行，不急。")
                .font(.footnote).foregroundStyle(Ink.muted).padding(10).frame(maxWidth: .infinity, alignment: .leading)
                .background(Ink.soft, in: RoundedRectangle(cornerRadius: 12))
            HStack {
                link("学习报告", subtitle: "今天 \(PracticeRules.duration(log.todayMinutes))") { ReportScreen(log: log) }
                link("假期", subtitle: "还有 \(log.availableLeave) 天可请") { LeaveScreen(log: log) }
            }
            HStack {
                link("书斋商店", subtitle: "灵石 \(log.practice.stones)") { DecorScreen(log: log, shop: true) }
                link("狐谱", subtitle: tails == 9 ? "可以出关了" : "修满后收进这里") { FoxBookScreen(log: log) }
            }
        }
    }

    private func link<Destination: View>(_ title: String, subtitle: String,
                                         @ViewBuilder destination: () -> Destination) -> some View {
        NavigationLink(destination: destination()) {
            VStack(alignment: .leading, spacing: 6) {
                Text(title).fontWeight(.medium)
                Text(subtitle).font(.footnote).foregroundStyle(Ink.muted)
            }
            .studyCard()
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

struct StudyPage<Content: View>: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.horizontalSizeClass) private var horizontalSize
    @Environment(\.setStudyDetailVisible) private var setDetailVisible
    @State private var pageID = UUID()
    let title: String
    let content: Content
    let detail: Bool

    init(_ title: String, detail: Bool = false, @ViewBuilder content: () -> Content) {
        self.title = title
        self.detail = detail
        self.content = content()
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 8) {
                    if detail {
                        Button { dismiss() } label: {
                            Image(systemName: horizontalSize == .regular ? "chevron.left" : "arrow.left")
                                .font(.system(size: horizontalSize == .regular ? 17 : 23, weight: .medium))
                                .frame(width: 44, height: 44)
                                .background(horizontalSize == .regular ? Ink.soft : Color.clear, in: Circle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("返回")
                        .accessibilityIdentifier("studyPageBack")
                    }
                    Text(title).font(.system(size: detail && horizontalSize == .regular ? 34 : 26, weight: .bold))
                        .accessibilityAddTraits(.isHeader)
                }
                content
            }
            .frame(maxWidth: 620)
            .padding(24)
            .frame(maxWidth: .infinity)
        }
        .scrollIndicators(.hidden)
        .background(Ink.paper.ignoresSafeArea())
        .foregroundStyle(Ink.text)
        .toolbar(.hidden, for: .navigationBar)
        .onAppear { if detail { setDetailVisible(pageID, true) } }
        .onDisappear { if detail { setDetailVisible(pageID, false) } }
    }
}

struct FoxBookScreen: View {
    @ObservedObject var log: StudyLog
    @State private var confirm = false
    @State private var newCycle = false
    @State private var errorMessage: String?
    private var prefs = AppPreferences()

    init(log: StudyLog) { self.log = log }

    var body: some View {
        let hours = Double(log.practice.minutes) / 60
        let tails = PracticeRules.tails(hours: hours, goal: prefs.goalHours)
        let examEnded = prefs.examDate.map { log.calendar.startOfDay(for: $0) < log.calendar.startOfDay(for: Date()) } ?? false
        StudyPage("狐谱", detail: true) {
            VStack(spacing: 10) {
                AningFox(tails: tails, coat: prefs.coat, cushion: prefs.cushion, ornament: prefs.ornament)
                    .frame(width: 120)
                Text("\(prefs.foxName) · \(PracticeRules.names[tails - 1])").font(.title2)
                Text(prefs.examName.isEmpty ? "长期修行" : prefs.examName).font(.footnote).foregroundStyle(Ink.muted)
                Text("修为 \(hours.formatted(.number.precision(.fractionLength(0...1)))) / \(prefs.goalHours.formatted()) 小时")
                    .font(.subheadline)
                if tails == 9 || examEnded {
                    Button(tails == 9 ? "圆满出关" : "考试已过 · 出关") { confirm = true }.buttonStyle(StudyButton())
                } else {
                    Text("修满九尾或考试结束后，可以出关收入狐谱")
                        .font(.footnote).foregroundStyle(Ink.muted).multilineTextAlignment(.center)
                }
                if let errorMessage { Text(errorMessage).foregroundStyle(Ink.accent) }
            }.frame(maxWidth: .infinity).studyCard()
            Text("已收入狐谱 · \(log.practice.chapters.count) 只").font(.headline)
            if log.practice.chapters.isEmpty {
                Text("狐谱还空着。开启新的修行时，这一轮的故事会收在这里。")
                    .foregroundStyle(Ink.muted).studyCard()
            }
            ForEach(log.practice.chapters) { chapter in
                HStack {
                    AningFox(tails: chapter.tails).frame(width: 76)
                    VStack(alignment: .leading, spacing: 5) {
                        Text("\(chapter.name) · \(PracticeRules.names[chapter.tails - 1])").fontWeight(.medium)
                        Text(chapter.goal)
                        Text("\(chapter.startedAt.formatted(date: .numeric, time: .omitted)) — \(chapter.endedAt.formatted(date: .numeric, time: .omitted))")
                        Text(PracticeRules.duration(Int((chapter.hours * 60).rounded())))
                        Text(chapter.tails == 9 ? "圆满" : "出关").font(.caption).foregroundStyle(Ink.accent)
                    }
                    .font(.subheadline)
                }
                .studyCard()
            }
        }
        .navigationDestination(isPresented: $newCycle) { GoalSetup(log: log, firstRun: false, newCycle: true) }
        .alert("出关", isPresented: $confirm) {
            Button("出关", action: archive)
            Button("再想想", role: .cancel) {}
        } message: { Text("\(prefs.foxName) 会收进狐谱，修为从一尾重新开始。学习记录和假期会保留。") }
    }

    private func archive() {
        do {
            try log.archive(name: prefs.foxName, goal: prefs.examName.isEmpty ? "长期修行" : prefs.examName,
                            goalHours: prefs.goalHours)
            prefs.examName = ""
            prefs.examDateValue = 0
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
        StudyPage("假期请假", detail: true) {
            VStack(alignment: .leading, spacing: 12) {
                Text("可请假").font(.subheadline).foregroundStyle(Ink.paper.opacity(0.75))
                Text("\(log.availableLeave) 天").font(.system(size: 36, weight: .light)).monospacedDigit()
                Text("每学满 10 小时换 1 天假，最多存 7 天。请假那天不算断签，也不会让尾巴变暗。")
                    .font(.footnote).foregroundStyle(Ink.paper.opacity(0.75))
            }
            .foregroundStyle(Ink.paper)
            .padding(20).frame(maxWidth: .infinity, alignment: .leading)
            .background(Ink.text, in: RoundedRectangle(cornerRadius: 20))
            if log.availableLeave > 0 {
                VStack(alignment: .leading, spacing: 12) {
                    Text("从哪天开始").font(.headline)
                    HStack(spacing: 8) {
                        startDay("今天", tomorrow: false)
                        startDay("明天", tomorrow: true)
                    }
                    Stepper(value: $days, in: 1...max(1, log.availableLeave)) {
                        LabeledContent("请假天数", value: "\(days) 天")
                    }
                    Text("这几天").font(.subheadline.bold())
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 126), spacing: 8)], alignment: .leading) {
                        ForEach(log.plannedLeave(start: start, days: days, now: today), id: \.self) { day in
                            Text(dateLabel(day, includeWeekday: true)).font(.caption)
                                .padding(8).frame(maxWidth: .infinity)
                                .background(Ink.soft, in: RoundedRectangle(cornerRadius: 8))
                        }
                    }
                    Button("请 \(days) 天假", action: request).buttonStyle(StudyButton())
                }
                .studyCard()
            }
            if let confirmation { Text(confirmation).font(.footnote).foregroundStyle(Ink.muted) }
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
        .onAppear { today = log.calendar.startOfDay(for: Date()) }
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

    private func startDay(_ title: String, tomorrow value: Bool) -> some View {
        Button { tomorrow = value } label: {
            Text(title).frame(maxWidth: .infinity, minHeight: 44)
                .foregroundStyle(tomorrow == value ? Ink.paper : Ink.text)
                .background(tomorrow == value ? Ink.text : Ink.soft, in: RoundedRectangle(cornerRadius: 12))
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
            if let last = preview.last, try log.requestLeave(start: start, days: days, now: today) {
                confirmation = "已请假到 \(dateLabel(last))"
            } else { status = "可用假期不足，请重新选择。" }
        } catch { status = "暂时无法请假，请重试。" }
    }
}

struct DecorScreen: View {
    @ObservedObject var log: StudyLog
    let shop: Bool
    @State private var category = DecorItem.Category.coat
    @State private var selected: DecorItem?
    @State private var pendingPurchase: DecorItem?
    @State private var errorMessage: String?
    private var prefs = AppPreferences()

    init(log: StudyLog, shop: Bool) {
        self.log = log
        self.shop = shop
    }

    private var tails: Int { PracticeRules.tails(hours: Double(log.practice.minutes) / 60, goal: prefs.goalHours) }
    private var unlockedTails: Int { max(tails, log.practice.chapters.map(\.tails).max() ?? 1) }
    private var items: [DecorItem] { DecorItem.catalog.filter { $0.category == category } }
    private var preview: DecorItem? { selected ?? items.first { $0.key == equippedKey(category) } ?? items.first }

    var body: some View {
        StudyPage(shop ? "书斋商店" : "书斋装扮", detail: true) {
            if shop {
                Label("\(log.practice.stones) 颗灵石", systemImage: "diamond")
                    .font(.subheadline).foregroundStyle(Ink.gold).frame(maxWidth: .infinity, alignment: .trailing)
            }
            previewPanel
            categoryTabs
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 4), spacing: 8) {
                ForEach(items, content: itemTile)
            }
            if shop {
                Text("灵石只能靠专注获得，每专注 1 分钟得 1 颗")
                    .font(.footnote).foregroundStyle(Ink.muted).frame(maxWidth: .infinity)
            }
            if let preview { action(for: preview) }
        }
        .onChange(of: category) { _ in selected = nil }
        .alert("兑换装扮？", isPresented: Binding(get: { pendingPurchase != nil }, set: {
            if !$0 { pendingPurchase = nil }
        }), presenting: pendingPurchase) { item in
            Button("兑换") { purchase(item) }
            Button("取消", role: .cancel) {}
        } message: { item in Text("用 \(item.cost) 颗灵石兑换「\(item.title)」。") }
        .alert("书斋", isPresented: Binding(get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } })) {
            Button("好", role: .cancel) {}
        } message: { Text(errorMessage ?? "") }
    }

    private var previewPanel: some View {
        VStack(spacing: 6) {
            ZStack {
                Circle().fill(Ink.paper).frame(width: 138)
                AningFox(tails: tails,
                         coat: category == .coat ? preview?.key ?? prefs.coat : prefs.coat,
                         cushion: category == .cushion ? preview?.key ?? prefs.cushion : prefs.cushion,
                         ornament: category == .ornament ? preview?.key ?? prefs.ornament : prefs.ornament)
                    .frame(width: 164)
            }
            if let preview {
                Text(preview.title).font(.system(size: 20, weight: .bold))
                Text(preview.subtitle).font(.footnote).foregroundStyle(Ink.muted)
            }
        }
        .padding(15)
        .frame(maxWidth: .infinity)
        .background(Ink.soft, in: RoundedRectangle(cornerRadius: 24))
    }

    private var categoryTabs: some View {
        HStack(spacing: 4) {
            ForEach(DecorItem.Category.allCases) { item in
                Button { category = item } label: {
                    Text(item.rawValue).fontWeight(.medium)
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .foregroundStyle(category == item ? Ink.paper : Ink.muted)
                        .background(category == item ? Ink.text : Color.clear, in: RoundedRectangle(cornerRadius: 12))
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(category == item ? .isSelected : [])
            }
        }
        .padding(4)
        .background(Ink.soft, in: RoundedRectangle(cornerRadius: 16))
    }

    private func itemTile(_ item: DecorItem) -> some View {
        let applied = equippedKey(item.category) == item.key
        let owned = isAvailable(item)
        let label = applied ? "使用中" : owned ? "已拥有" : item.cost == 0 ? "修到\(PracticeRules.names[item.tails - 1])" : "◇ \(item.cost)"
        return Button { selected = item } label: {
            VStack(spacing: 4) {
                thumbnail(item)
                Text(item.title).font(.system(size: 14, weight: .medium)).lineLimit(1).minimumScaleFactor(0.8)
                Text(label).font(.caption2).lineLimit(1)
                    .foregroundStyle(applied ? Ink.accent : item.cost > 0 && !owned ? Ink.gold : Ink.muted)
            }
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity)
            .background(Ink.card, in: RoundedRectangle(cornerRadius: 17))
            .overlay(RoundedRectangle(cornerRadius: 17).strokeBorder(
                preview?.id == item.id ? Ink.text : Color.clear, lineWidth: 2))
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
        }
    }

    @ViewBuilder private func action(for item: DecorItem) -> some View {
        if equippedKey(item.category) == item.key {
            Text("使用中").font(.footnote).foregroundStyle(Ink.muted).frame(maxWidth: .infinity, minHeight: 48)
        } else if isAvailable(item) {
            Button("使用「\(item.title)」") { apply(item) }.buttonStyle(StudyButton())
        } else if item.cost > 0 && shop {
            Button("用 \(item.cost) 颗灵石兑换") {
                if log.practice.stones >= item.cost { pendingPurchase = item }
                else { errorMessage = "灵石不足。" }
            }
            .buttonStyle(StudyButton())
        } else if item.cost > 0 {
            NavigationLink("去书斋商店") { DecorScreen(log: log, shop: true) }
                .frame(maxWidth: .infinity, minHeight: 48)
        } else {
            Text("修到\(PracticeRules.names[item.tails - 1])解锁")
                .font(.footnote).foregroundStyle(Ink.muted).frame(maxWidth: .infinity, minHeight: 48)
        }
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
        selected = item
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
        selected = nil
    }
}
