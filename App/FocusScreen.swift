import AVFoundation
import Photos
import SwiftUI

struct FocusScreen: View {
    let plan: FocusPlan
    let normalAppearance: ColorScheme
    let openFoxBook: () -> Void
    @ObservedObject var log: StudyLog
    @ObservedObject var companion: CompanionCoordinator
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var clock: FocusClock
    @State private var camera = FocusCamera()
    @State private var cameraWindow = CameraWindowOrientation()
    @State private var captureOrientation = AVCaptureVideoOrientation.portrait
    @State private var cameraRun: UUID?
    @State private var observation = FocusCamera.Observation.starting
    @State private var monitor = PresenceMonitor()
    private var reading: FocusCamera.Reading { observation.reading }
    @State private var hint: PresenceQuality.Status?
    @State private var hintHistory: [PresenceQuality.Status: [TimeInterval]] = [:]
    @State private var backgroundedAt: Date?
    @State private var backgroundedInContinueMode = false
    @State private var showBgFocusHint = false
    @State private var bgFocusSwitchText = ""
    @State private var notice: String?
    @State private var noticeUntil: TimeInterval = 0
    #if DEBUG
    @State private var replay = FocusPresenceReplay.configured
    private let skipAutomaticDimming = ProcessInfo.processInfo.environment["NINGSHEN_UI_DISABLE_AUTO_DIM"] == "1"
    #endif
    @State private var result: StudyRecord?
    @State private var settlement: FocusSettlement?
    @State private var saveFailed = false
    @State private var sessionHadZeroPractice = false
    @AppStorage("reminderEnabled") private var reminderEnabled = false
    @AppStorage("reminderTime") private var reminderTime = "19:30"
    @State private var enablingReminder = false
    @State private var reminderSavedInCard = false
    @State private var reminderStatus: String?
    @State private var showWidgetGuide = false
    @State private var showRewardShop = false
    @State private var settlementRevealed = false
    @State private var shownMinutes = 0.0
    @State private var progressReveal = 0.0
    @State private var stampScale: CGFloat = 1.7
    @State private var stampOpacity = 0.0
    @State private var endConfirmation = false
    @State private var preparingCamera = true
    @State private var countdown = 3
    @State private var nextCountAt: TimeInterval = 0
    @State private var lastTouch: TimeInterval = 0
    @State private var dimmed = false
    @State private var savedBrightness: CGFloat?
    @State private var dimmedDisplay: UIScreen?
    @State private var holdProgress = 0.0
    @State private var restUntil: Date?
    @State private var restFinished = false
    @State private var tailGrowth = 0.0
    @State private var tailGlow = false
    @State private var showTailText = false
    @State private var stage = Stage.focus
    @State private var lastInteractionPollAt: TimeInterval = 0
    private var prefs = AppPreferences()

    private enum Stage { case focus, done, rest, newTail, memoryCard }

    init(
        plan: FocusPlan,
        log: StudyLog,
        companion: CompanionCoordinator = CompanionCoordinator(),
        normalAppearance: ColorScheme,
        openFoxBook: @escaping () -> Void
    ) {
        self.plan = plan
        self.log = log
        self.companion = companion
        self.normalAppearance = normalAppearance
        self.openFoxBook = openFoxBook
        _clock = State(initialValue: FocusClock(targetSeconds: Double(plan.minutes * 60)))
    }

    var body: some View {
        GeometryReader { geometry in
            let tablet = geometry.size.width >= 700
            let wide = geometry.size.width >= 900 && geometry.size.width > geometry.size.height
            ScrollView {
                VStack(spacing: 18) {
                    switch stage {
                    case .focus: timer(tablet: tablet, wide: wide)
                    case .done:
                        if let result { summary(result, tablet: tablet, wide: wide, width: geometry.size.width) }
                    case .rest: rest(tablet: tablet, wide: wide, width: geometry.size.width)
                    case .newTail: newTail(tablet: tablet, wide: wide, width: geometry.size.width)
                    case .memoryCard:
                        if let result, let settlement {
                            MemoryCardScreen(artwork: MemoryCardArtwork(
                                tails: settlement.tailsAfter,
                                practiceMinutes: log.practice.minutes,
                                date: result.day(in: log.calendar),
                                coat: prefs.coat, cushion: prefs.cushion, ornament: prefs.ornament
                            ), tablet: tablet, wide: wide, finish: { dismiss() })
                        }
                    }
                }
                .frame(maxWidth: wide
                    ? 1080 : tablet ? (stage == .done || stage == .newTail ? 660 : 620) : 480)
                .frame(minHeight: max(0, geometry.size.height - 48))
                .padding(24)
                .frame(maxWidth: .infinity)
            }
            .scrollIndicators(.hidden)
            .accessibilityHidden(stage == .focus && (endConfirmation || dimmed))
            .overlay {
                if stage == .focus && endConfirmation {
                    endDialog(width: min(geometry.size.width * 0.86, 420))
                }
            }
        }
        .background {
            CameraWindowReader(windowOrientation: cameraWindow).allowsHitTesting(false).accessibilityHidden(true)
        }
        .background((nightStage ? Ink.color(0x181614) : Ink.paper).ignoresSafeArea())
        .foregroundStyle(nightStage ? Ink.color(0xEDE6DA) : Ink.text)
        .preferredColorScheme(nightStage ? .dark : normalAppearance)
        .fullScreenCover(isPresented: $showRewardShop) {
            DecorScreen(log: log, shop: true)
                .preferredColorScheme(normalAppearance)
        }
        .overlay {
            if dimmed && stage == .focus {
                Button(action: wake) {
                    ZStack(alignment: .bottom) {
                        Color.black.opacity(0.72).ignoresSafeArea()
                        Text("已调暗省电 · 轻触屏幕唤醒")
                            .font(.footnote).foregroundStyle(Ink.muted).padding(.bottom, 136)
                    }
                }
                .buttonStyle(.plain)
                .accessibilityLabel("唤醒屏幕")
                .accessibilityIdentifier("wakeFocusScreen")
            }
        }
        .overlay(alignment: .bottom) {
            if clock.showReminder && stage == .focus && !endConfirmation {
                ZStack(alignment: .bottom) {
                    Color.black.opacity(0.48).ignoresSafeArea()
                        .accessibilityHidden(true)
                    reminderCard
                }
            } else if showBgFocusHint && stage == .focus && !endConfirmation {
                ZStack(alignment: .bottom) {
                    Color.black.opacity(0.48).ignoresSafeArea()
                        .onTapGesture {
                            showBgFocusHint = false
                            wake()
                        }
                        .accessibilityHidden(true)
                    bgFocusHintCard
                }
            }
        }
        .overlay(alignment: .top) {
            if stage == .focus, let notice, !clock.showReminder && !endConfirmation && !dimmed {
                Text(notice)
                    .font(.subheadline)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 16).padding(.vertical, 10)
                    .background(Ink.card, in: Capsule())
                    .padding(.horizontal, 20).padding(.top, 10)
                    .accessibilityIdentifier("focusRecoveryNotice")
                    .allowsHitTesting(false)
            }
        }
        #if DEBUG
        .overlay(alignment: .topTrailing) {
            if stage == .focus, !endConfirmation, let replay,
               clock.showReminder || (hint != nil && replay.canAdvanceFromPlacementHint && reading != .unavailable) {
                Button("推进摄像头回放") { self.replay?.advance() }
                    .padding(12)
                    .background(Ink.card, in: Capsule())
                    .accessibilityIdentifier("advanceFocusCameraReplay")
            }
        }
        #endif
        .interactiveDismissDisabled()
        .onAppear(perform: start)
        .onDisappear {
            UIApplication.shared.isIdleTimerDisabled = false
            restoreBrightness()
            FocusNotification.cancelFocusComplete()
            StudyAudio.shared.stop()
            stopCamera()
        }
        .onChange(of: scenePhase, perform: handlePhase)
        .task {
            await prepareCamera()
            while !Task.isCancelled {
                tick()
                do { try await Task.sleep(for: .milliseconds(200)) }
                catch { break }
            }
        }
        .onChange(of: clock.waiting) {
            if $0 {
                wake()
                UIImpactFeedbackGenerator(style: .light).impactOccurred()
            }
        }
        .onChange(of: clock.showReminder) { if $0 { UINotificationFeedbackGenerator().notificationOccurred(.warning) } }
    }

    private var nightStage: Bool { stage == .focus || stage == .newTail || stage == .memoryCard }

    private func endDialog(width: CGFloat) -> some View {
        ZStack {
            Ink.color(0x060403).opacity(0.64).ignoresSafeArea().accessibilityHidden(true)
            VStack(spacing: 18) {
                Text("现在就结束吗？")
                    .font(.title2)
                    .accessibilityAddTraits(.isHeader)
                Text(clock.focused < 300 ? "不满 5 分钟的专注\n不会计入修为" : "结束后会马上结算这次专注。")
                    .font(.body)
                    .foregroundStyle(Ink.muted)
                    .multilineTextAlignment(.center)
                Button("再坚持一下", action: continueFocus).buttonStyle(StudyButton())
                Button(action: confirmEnd) {
                    Text("结束本次").frame(minHeight: 44).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            .padding(24)
            .frame(width: width)
            .foregroundStyle(Ink.text)
            .background(Ink.paper, in: RoundedRectangle(cornerRadius: 24))
            .environment(\.colorScheme, normalAppearance)
            .accessibilityAction(.escape) { continueFocus() }
        }
    }

    private func timer(tablet: Bool, wide: Bool) -> some View {
        VStack(spacing: 14) {
            HStack {
                Text("\(plan.subject) · 第 \(log.todaySessionCount + 1) 个番茄")
                    .scaledFont(tablet ? 22 : 16, weight: .medium, relativeTo: tablet ? .title2 : .callout)
                Spacer()
                Button {
                    wake()
                    prefs.noise = prefs.noise.next
                    if countdown == 0 { StudyAudio.shared.play(prefs.noise, allowBackground: prefs.allowBackgroundFocus) }
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "waveform").font(.title3)
                            .frame(width: 44, height: 44)
                            .background(Ink.color(0x23201C), in: Circle())
                            .overlay(Circle().strokeBorder(Ink.line))
                        Text(prefs.noise == .off ? "关" : prefs.noise.title)
                            .font(.caption).foregroundStyle(Ink.muted)
                    }
                }
                .buttonStyle(.plain)
                .accessibilityLabel("白噪音，\(prefs.noise == .off ? "关" : prefs.noise.title)")
            }
            if countdown == 0 { cameraBanner }
            Spacer(minLength: 16)
            if countdown > 0 {
                VStack(spacing: 16) {
                    Text("\(countdown)")
                        .scaledFont(88, weight: .light, relativeTo: .largeTitle).monospacedDigit()
                        .opacity(preparingCamera ? 0 : 1)
                        .accessibilityHidden(preparingCamera)
                    Text("坐好，马上开始").font(.subheadline).foregroundStyle(Ink.muted)
                }
                .frame(minHeight: tablet ? 460 : 330)
            } else {
                let layout = wide ? AnyLayout(HStackLayout(spacing: 32)) : AnyLayout(VStackLayout(spacing: tablet ? 28 : 14))
                layout {
                    if tablet {
                        let circleSize: CGFloat = wide ? 360 : 420
                        ZStack {
                            Circle().fill(Ink.card).overlay(Circle().stroke(Ink.line))
                            fox(size: circleSize - 38, open: clock.waiting, breathing: true)
                        }.frame(width: circleSize, height: circleSize)
                    } else {
                        fox(size: 260, open: clock.waiting, breathing: true)
                    }
                    timerReadout(tablet: tablet, wide: wide)
                }.frame(maxWidth: .infinity)
            }
            Spacer(minLength: 18)
            stopControl
        }
        .simultaneousGesture(TapGesture().onEnded { wake() })
    }

    private func timerReadout(tablet: Bool, wide: Bool) -> some View {
        VStack(spacing: tablet ? 18 : 14) {
            if tablet { Text(statusText).font(.body).foregroundStyle(Ink.muted) }
            Text(clockString(clock.displayedSeconds))
                .scaledFont(wide ? 128 : tablet ? 138 : 52, weight: .light, relativeTo: .largeTitle)
                .monospacedDigit()
                .minimumScaleFactor(0.5)
                .lineLimit(1)
                .accessibilityLabel("专注计时 \(StudyRecord.duration(clock.displayedSeconds))")
            if tablet {
                VStack(spacing: 10) {
                    if plan.minutes > 0 {
                        ProgressView(value: min(1, clock.focused / Double(plan.minutes * 60))).tint(Ink.gold)
                    }
                    HStack {
                        Text("已专注 \(Int(clock.focused) / 60) 分钟")
                        Spacer()
                        Text(plan.minutes == 0 ? "不限时" : "共 \(plan.minutes) 分钟")
                    }.font(.footnote).foregroundStyle(Ink.muted)
                }.frame(maxWidth: 480)
            } else {
                Text(statusText).font(.subheadline).multilineTextAlignment(.center).foregroundStyle(Ink.muted)
            }
        }
        .frame(maxWidth: tablet ? .infinity : nil)
    }

    private var stopControl: some View {
        VStack(spacing: 9) {
            ZStack {
                Circle().stroke(Ink.line, lineWidth: 3)
                Circle().trim(from: 0, to: holdProgress).stroke(Ink.text, lineWidth: 3).rotationEffect(.degrees(-90))
                Circle().fill(Ink.color(0x23201C)).padding(4)
                RoundedRectangle(cornerRadius: 3).fill(Ink.color(0xEDE6DA)).frame(width: 14, height: 14)
            }
            .frame(width: 68, height: 68)
            .contentShape(Circle())
            .onLongPressGesture(minimumDuration: 1.5, maximumDistance: 24, pressing: { pressing in
                wake()
                if pressing {
                    withAnimation(.linear(duration: 1.5)) { holdProgress = 1 }
                } else { holdProgress = 0 }
            }, perform: requestEnd)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("按住一点五秒结束专注")
            .accessibilityIdentifier("holdToStop")
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { requestEnd() }
            Text("按住一点五秒结束").font(.footnote).foregroundStyle(Ink.muted)
            Button { requestEndByButton() } label: {
                Text("结束专注")
                    .font(.subheadline)
                    .frame(minWidth: 92, minHeight: 44)
                    .overlay(Capsule().strokeBorder(Ink.line))
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .foregroundStyle(Ink.muted)
            .accessibilityLabel("结束专注")
            .accessibilityHint("双击后确认结束本轮专注")
            .accessibilityIdentifier("endFocusButton")
        }
    }

    @ViewBuilder private var cameraBanner: some View {
        if observation.reason == .interrupted {
            Text("摄像头暂时被系统中断，计时会继续。").font(.footnote).studyCard()
        } else if reading == .unavailable {
            let needsPermission = observation.reason == .permission
            HStack {
                Text(needsPermission ? "摄像头没开，这次只计时，不统计走神" : "阿凝暂时看不清，这次先只计时，不统计走神")
                    .font(.footnote)
                    .accessibilityIdentifier("focusCameraFallback")
                Spacer()
                if needsPermission, let settings = URL(string: UIApplication.openSettingsURLString) {
                    Link("去开启", destination: settings).frame(minHeight: 44)
                        .accessibilityIdentifier("openFocusCameraSettings")
                }
            }.studyCard()
        } else if let hint {
            HStack {
                Text(hintText(hint)).font(.footnote)
                    .accessibilityIdentifier("focusCameraPlacementHint")
                Spacer()
                Button("知道了") { self.hint = nil; wake() }.frame(minHeight: 44)
            }.studyCard()
        }
    }

    private var reminderCard: some View {
        let turned = clock.interruptionKind == .turned
        return VStack(spacing: 16) {
            Text("\(turned ? "你看向别处" : "你离开了") \(StudyRecord.duration(Int(clock.interruption)))")
                .font(.title2).accessibilityIdentifier("focusDistractionReminder")
            Text(turned ? "阿凝在等你。转回来就会自动继续。" : "阿凝在等你。回到座位就会自动继续。")
                .font(.subheadline).foregroundStyle(Ink.muted).multilineTextAlignment(.center)
            Button(turned ? "我转回来了" : "我回来了") { clock.dismissReminder() }
                .buttonStyle(StudyButton())
            Button(turned ? "我一直在看，是误报" : "我一直在，是误报") {
                if turned { monitor.resetYaw() }
                clock.markFalseAlarm()
            }
                .frame(minHeight: 44).buttonStyle(.plain)
        }
        .padding(24)
        .frame(maxWidth: 440)
        .foregroundStyle(Ink.text)
        .background(Ink.paper, in: RoundedRectangle(cornerRadius: 28))
        .environment(\.colorScheme, normalAppearance)
        .padding(.horizontal, 12)
    }

    private var bgFocusHintCard: some View {
        VStack(spacing: 14) {
            Text(bgFocusSwitchText)
                .font(.headline)
                .multilineTextAlignment(.center)
                .accessibilityIdentifier("focusBackgroundHintTitle")
            Text("习惯按电源键熄屏或切出查资料时继续计时？开启后锁屏也能安心专注。")
                .font(.subheadline)
                .foregroundStyle(Ink.muted)
                .multilineTextAlignment(.center)
            Button("开启后台与熄屏继续计时") {
                prefs.allowBackgroundFocus = true
                showBgFocusHint = false
                if countdown == 0 {
                    StudyAudio.shared.play(prefs.noise, allowBackground: true)
                }
                displayNotice("已开启后台与熄屏继续计时")
                wake()
            }
            .buttonStyle(StudyButton())
            .accessibilityIdentifier("enableBackgroundFocusFromHint")
            Button("保持严格防切屏") {
                showBgFocusHint = false
                wake()
            }
            .frame(minHeight: 44)
            .foregroundStyle(Ink.muted)
            .buttonStyle(.plain)
            .accessibilityIdentifier("keepStrictFocusFromHint")
        }
        .padding(24)
        .frame(maxWidth: 440)
        .foregroundStyle(Ink.text)
        .background(Ink.paper, in: RoundedRectangle(cornerRadius: 28))
        .environment(\.colorScheme, normalAppearance)
        .padding(.horizontal, 12)
    }

    private func summary(_ record: StudyRecord, tablet: Bool, wide: Bool, width: CGFloat) -> some View {
        let layout = wide ? AnyLayout(HStackLayout(alignment: .top, spacing: 28))
            : AnyLayout(VStackLayout(spacing: tablet ? 24 : 12))
        return layout {
            if tablet {
                tabletSummary(record, foxSize: wide ? min(260, width * 0.18) : 260)
            } else {
                compactSummary(record)
            }
            VStack(spacing: 12) {
                if !saveFailed && (tablet || (settlement?.stones ?? 0) > 0) {
                    rewardCard(record, tablet: tablet)
                }
                if shouldShowRetentionHook {
                    retentionHookCard(record, tablet: tablet)
                }
                Spacer(minLength: 16)
                summaryActions(tablet: tablet, wide: wide)
            }
            .frame(width: wide ? min(360, (width - 48) * 0.33) : nil)
        }
        .task(id: record.id) { await revealSettlement(record) }
    }

    @MainActor private func revealSettlement(_ record: StudyRecord) async {
        guard !settlementRevealed else { return }
        settlementRevealed = true
        if reduceMotion {
            shownMinutes = Double(record.minutes)
            progressReveal = 1
            stampScale = 1
            stampOpacity = 1
            return
        }

        withAnimation(.linear(duration: 0.8)) { shownMinutes = Double(record.minutes) }
        do {
            try await Task.sleep(for: .milliseconds(350))
            withAnimation(.easeOut(duration: 1.2)) { progressReveal = 1 }
            guard settlement?.reachedGoal == true else { return }
            withAnimation(.easeOut(duration: 0.294)) {
                stampScale = 0.94
                stampOpacity = 1
            }
            try await Task.sleep(for: .milliseconds(294))
            UIImpactFeedbackGenerator(style: .medium).impactOccurred()
            withAnimation(.spring(response: 0.25, dampingFraction: 0.75)) { stampScale = 1 }
        } catch {
            progressReveal = 1
            stampScale = 1
            stampOpacity = 1
        }
    }

    private func compactSummary(_ record: StudyRecord) -> some View {
        VStack(spacing: 12) {
            if settlement?.reachedGoal == true {
                settlementSeal(size: 80)
                    .accessibilityLabel("功课已毕")
                Text("今天的目标完成了").font(.footnote).foregroundStyle(Ink.muted)
            } else { fox(size: 80) }
            Text("这一轮").font(.subheadline).foregroundStyle(Ink.muted)
            settlementMinutes(record, tablet: false)
            Text("走神 \(record.reminders) 次，离开的时间不计入").font(.footnote).foregroundStyle(Ink.muted)
            if let switches = record.switches, switches > 0 {
                Text("切屏 \(switches) 次").font(.footnote).foregroundStyle(Ink.muted)
            }
            VStack(alignment: .leading, spacing: 8) {
                Text("修为 +\(settlement?.gain ?? 0)").fontWeight(.medium)
                ProgressView(value: progressReveal * tailProgress).tint(Ink.text)
                    .accessibilityLabel("当前尾段修为进度")
                Text(settlementTailLabel).font(.footnote).foregroundStyle(Ink.muted)
                if settlement != nil && !saveFailed {
                    Divider()
                    VStack(alignment: .leading, spacing: 4) {
                        Text(nextTailProgress.displayText)
                        Text(nextCoatProgress.displayText)
                    }
                    .font(.footnote)
                    .foregroundStyle(Ink.muted)
                }
            }
            .studyCard()
            if record.minutes < 5 { Text("满 5 分钟开始积累修为").font(.footnote).foregroundStyle(Ink.muted) }
        }
    }

    private func tabletSummary(_ record: StudyRecord, foxSize: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 28) {
            HStack(spacing: 22) {
                settlementSeal(size: 96)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 8) {
                    Text("功课已毕").scaledFont(40, weight: .bold, relativeTo: .largeTitle).tracking(6)
                        .accessibilityAddTraits(.isHeader)
                    if settlement?.reachedGoal == true {
                        Text("今天的目标完成了").foregroundStyle(Ink.accent)
                    }
                }
            }
            HStack(spacing: 24) {
                VStack(alignment: .leading, spacing: 13) {
                    Text("这一轮").font(.subheadline).foregroundStyle(Ink.muted)
                    settlementMinutes(record, tablet: true)
                    Text("走神 \(record.reminders) 次，离开的时间不计入 · 切屏 \(record.switches ?? 0) 次")
                        .font(.subheadline).foregroundStyle(Ink.muted)
                    Text("修为 +\(settlement?.gain ?? 0)").scaledFont(22, weight: .bold, relativeTo: .title2)
                    Text(settlementTailLabel).font(.footnote).foregroundStyle(Ink.muted)
                    GeometryReader { geometry in
                        Capsule().fill(Ink.paper).overlay(alignment: .leading) {
                            Capsule().fill(Ink.text).frame(width: geometry.size.width * CGFloat(progressReveal * tailProgress))
                        }
                    }
                    .frame(height: 8)
                    .accessibilityHidden(true)
                    Text("当前尾段修为进度").font(.caption).foregroundStyle(Ink.muted)
                        .accessibilityValue("\(Int(tailProgress * 100))%")
                    if settlement != nil && !saveFailed {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(nextTailProgress.displayText)
                            Text(nextCoatProgress.displayText)
                        }
                        .font(.footnote)
                        .foregroundStyle(Ink.muted)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                ZStack {
                    Circle().fill(Ink.paper).overlay(Circle().strokeBorder(Ink.line))
                    fox(size: foxSize * 0.92)
                }
                .frame(width: foxSize, height: foxSize)
            }
        }
        .padding(36)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Ink.soft, in: RoundedRectangle(cornerRadius: 32))
    }

    private func settlementMinutes(_ record: StudyRecord, tablet: Bool) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: tablet ? 10 : 6) {
            SettlementMinuteCount(minutes: shownMinutes)
                .scaledFont(tablet ? 140 : 64, weight: tablet ? .bold : .light, relativeTo: .largeTitle)
                .monospacedDigit().lineLimit(1).minimumScaleFactor(0.5)
            Text("分钟").scaledFont(tablet ? 26 : 18, relativeTo: tablet ? .title : .body).fixedSize()
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(record.minutes) 分钟")
        .accessibilityIdentifier("focusResult")
    }

    private func settlementSeal(size: CGFloat) -> some View {
        let reachedGoal = settlement?.reachedGoal == true
        return Seal(top: "已功", bottom: "毕课").frame(width: size, height: size)
            .scaleEffect(reachedGoal ? stampScale : 1)
            .opacity(reachedGoal ? stampOpacity : 1)
    }

    private func rewardCard(_ record: StudyRecord, tablet: Bool) -> some View {
        let stones = settlement?.stones ?? 0
        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                Label("获得灵石", systemImage: "diamond").fontWeight(.medium)
                Spacer()
                Text("+\(stones)").font(tablet ? .largeTitle : .headline).foregroundStyle(Ink.gold)
            }
            if stones > 0 {
                VStack(spacing: 8) {
                    LabeledContent("专注 \(record.minutes) 分钟", value: "+\(record.minutes)")
                    if let goal = settlement?.goalStones, goal > 0 {
                        LabeledContent("达成每日目标", value: "+\(goal)")
                    }
                    if let settlement, settlement.streakStones > 0 {
                        LabeledContent("连续打卡 \(settlement.streakDays) 天", value: "+\(settlement.streakStones)")
                    }
                }
                .font(.footnote).foregroundStyle(Ink.muted)
            }
            Divider()
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text("现有 \(log.practice.stones) 颗")
                    if let item = DecorItem.catalog.filter({ $0.cost > 0 && !log.practice.owned.contains($0.id) })
                        .min(by: { $0.cost < $1.cost }) {
                        let remaining = item.cost - log.practice.stones
                        Text(remaining > 0 ? "再学 \(remaining) 分钟可换“\(item.title)”" : "够兑换“\(item.title)”了")
                    }
                }
                .font(.footnote).foregroundStyle(Ink.muted)
                Spacer(minLength: 12)
                Button("去兑换 ›") { showRewardShop = true }
                    .font(.footnote).foregroundStyle(Ink.gold)
                    .frame(minHeight: 44)
                    .accessibilityLabel("去书斋商店兑换")
                    .accessibilityIdentifier("openSettlementShop")
            }
        }
        .studyCard()
    }

    private func retentionHookCard(_ record: StudyRecord, tablet: Bool) -> some View {
        let timeText = completedTimeText(for: record.completedAt)
        let cornerRadius: CGFloat = tablet ? 24 : 20
        return VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("明日再聚")
                    .font(.headline)
                Spacer()
                Button {
                    prefs.retentionHookDismissed = true
                } label: {
                    Text("收起")
                        .font(.footnote)
                        .foregroundStyle(Ink.muted)
                        .frame(minWidth: 44, minHeight: 44, alignment: .trailing)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("dismissRetentionHook")
            }
            if reminderEnabled || reminderSavedInCard {
                HStack(spacing: 8) {
                    Image(systemName: "bell.badge")
                        .foregroundStyle(Ink.gold)
                        .accessibilityHidden(true)
                    Text("已约好每天 \(reminderTime) · 明天见")
                        .font(.subheadline)
                        .foregroundStyle(Ink.text)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityIdentifier("tomorrowReminderConfirmed")
            } else {
                VStack(alignment: .leading, spacing: 4) {
                    Text("明天这时一起？")
                        .font(.subheadline.weight(.medium))
                    Text("每天 \(timeText) 轻声唤你，\(prefs.foxName)在蒲团上等你")
                        .font(.footnote)
                        .foregroundStyle(Ink.muted)
                }
                if let reminderStatus {
                    Text(reminderStatus)
                        .font(.footnote)
                        .foregroundStyle(Ink.accent)
                        .accessibilityIdentifier("tomorrowReminderStatus")
                    if let url = URL(string: UIApplication.openSettingsURLString) {
                        Link("去设置开启通知", destination: url)
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(Ink.gold)
                            .frame(minHeight: 44)
                            .accessibilityIdentifier("openReminderSettings")
                    }
                }
                Button {
                    enableTomorrowReminder(at: record.completedAt)
                } label: {
                    Text(enablingReminder ? "正在设置提醒…" : "开启明日提醒（\(timeText)）")
                        .font(.subheadline.weight(.medium))
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .foregroundStyle(Ink.paper)
                        .background(Ink.text.opacity(enablingReminder ? 0.65 : 1), in: Capsule())
                }
                .buttonStyle(.plain)
                .disabled(enablingReminder)
                .accessibilityIdentifier("enableTomorrowReminder")
            }
            Divider()
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 8) {
                    Text("把\(prefs.foxName)放到桌面，明天点一下就能开场")
                        .font(.footnote)
                        .foregroundStyle(Ink.muted)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    Button {
                        withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.2)) {
                            showWidgetGuide.toggle()
                        }
                    } label: {
                        Text(showWidgetGuide ? "收起步骤" : "看看怎么加")
                            .font(.footnote.weight(.medium))
                            .foregroundStyle(Ink.gold)
                            .frame(minHeight: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("toggleWidgetGuide")
                }
                if showWidgetGuide {
                    Text("长按桌面空白处进入编辑 → 点左上角「+」→ 搜索「凝神」→ 添加小号桌面小组件")
                        .font(.footnote)
                        .foregroundStyle(Ink.muted)
                        .padding(12)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Ink.soft, in: RoundedRectangle(cornerRadius: 12))
                        .accessibilityIdentifier("widgetGuideSteps")
                }
            }
        }
        .padding(tablet ? 20 : 16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Ink.card, in: RoundedRectangle(cornerRadius: cornerRadius))
        .overlay(RoundedRectangle(cornerRadius: cornerRadius).strokeBorder(Ink.line))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("retentionHookCard")
    }

    @ViewBuilder private func summaryActions(tablet: Bool, wide: Bool) -> some View {
        if saveFailed, let result {
            Button("重试保存") { save(result) }.buttonStyle(StudyButton())
            Text("这次记录暂时没有保存。").font(.footnote).foregroundStyle(Ink.accent)
        } else if tablet {
            let layout = wide ? AnyLayout(VStackLayout(spacing: 12)) : AnyLayout(HStackLayout(spacing: 14))
            layout {
                if prefs.breakMinutes > 0 {
                    Button(action: beginRest) {
                        Text("休息 \(prefs.breakMinutes) 分钟").frame(minHeight: 60)
                    }
                    .buttonStyle(StudyButton())
                }
                ShareLink(item: shareSummary, subject: Text("凝神 · 今日打卡")) {
                    Text("分享今日打卡").frame(maxWidth: .infinity, minHeight: 56)
                        .background(Ink.card, in: Capsule())
                        .overlay(Capsule().strokeBorder(Ink.line))
                }
                .buttonStyle(.plain)
            }
            Button(grewTail ? "继续" : "完成", action: finishMilestone)
                .frame(maxWidth: .infinity, minHeight: 56).foregroundStyle(Ink.muted)
        } else {
            Button(grewTail ? "继续" : "完成", action: finishMilestone).buttonStyle(StudyButton())
            if prefs.breakMinutes > 0 {
                Button("休息 \(prefs.breakMinutes) 分钟", action: beginRest)
                    .frame(maxWidth: .infinity, minHeight: 48)
                    .background(Ink.card, in: Capsule())
            }
            ShareLink(item: shareSummary, subject: Text("凝神 · 今日打卡")) {
                Text("分享今日打卡")
            }.frame(minHeight: 44)
        }
    }

    private var shareSummary: String {
        PracticeRules.checkInShareText(foxName: prefs.foxName, minutes: log.todayMinutes, streak: log.streak)
    }

    private static let coatRequirements: [CoatRequirement] = DecorItem.catalog
        .filter { $0.category == .coat }
        .map { CoatRequirement(id: $0.id, key: $0.key, name: $0.title, cost: $0.cost, unlockTails: $0.tails) }

    private var nextTailProgress: NextTailProgress {
        PracticeRules.nextTailProgress(practiceMinutes: log.practice.minutes, goalHours: prefs.goalHours)
    }

    private var nextCoatProgress: NextCoatProgress {
        PracticeRules.nextCoatProgress(
            coats: Self.coatRequirements,
            ownedIDs: log.practice.owned,
            stoneBalance: log.practice.stones,
            unlockedTails: log.unlockedTails(goalHours: prefs.goalHours),
            practiceHours: Double(log.practice.minutes) / 60,
            goalHours: prefs.goalHours
        )
    }

    private var isFirstSession: Bool {
        sessionHadZeroPractice && (settlement?.gain ?? 0) > 0
    }

    private var shouldShowRetentionHook: Bool {
        settlement != nil && !saveFailed && !prefs.retentionHookDismissed
            && (isFirstSession || !reminderEnabled || reminderSavedInCard)
    }

    private func completedTimeText(for date: Date) -> String {
        let components = Calendar.current.dateComponents([.hour, .minute], from: date)
        guard let hour = components.hour, let minute = components.minute else { return "19:30" }
        return String(format: "%02d:%02d", hour, minute)
    }

    private func enableTomorrowReminder(at completedAt: Date) {
        guard !enablingReminder else { return }
        enablingReminder = true
        reminderStatus = nil
        let draft = ReminderDraft(enabled: true, time: completedAt)
        Task { @MainActor in
            defer { enablingReminder = false }
            do {
                try await draft.save(foxName: prefs.foxName)
                reminderSavedInCard = true
            } catch {
                SupportDiagnostics.record("结算页开启每日提醒失败")
                reminderStatus = error.localizedDescription
            }
        }
    }

    private var settlementTailLabel: String {
        let index = min(settlement?.tailsAfter ?? 1, 8)
        let current = floor(Double(log.practice.minutes) / 6) / 10
        let target = PracticeRules.thresholds(prefs.goalHours)[index]
        return "\(PracticeRules.names[index])  \(current.formatted())/\(target.formatted()) 小时"
    }

    private var tailProgress: Double {
        let thresholds = PracticeRules.thresholds(prefs.goalHours)
        let hours = Double(log.practice.minutes) / 60
        let count = PracticeRules.tails(hours: hours, goal: prefs.goalHours)
        guard count < 9 else { return 1 }
        let start = thresholds[count - 1]
        return min(1, max(0, (hours - start) / max(0.1, thresholds[count] - start)))
    }

    private var grewTail: Bool {
        guard let settlement else { return false }
        return settlement.tailsAfter > settlement.tailsBefore
    }

    private func rest(tablet: Bool, wide: Bool, width: CGFloat) -> some View {
        TimelineView(.periodic(from: .now, by: 1)) { timeline in
            let seconds = max(0, Int(ceil((restUntil ?? timeline.date).timeIntervalSince(timeline.date))))
            let dialSize: CGFloat = wide ? min(480, (width - 192) * 0.46) : tablet ? 520 : 240
            let layout = wide ? AnyLayout(HStackLayout(spacing: 64))
                : AnyLayout(VStackLayout(spacing: tablet ? 32 : 20))
            layout {
                if !wide { Spacer(minLength: 0) }
                restDial(seconds: seconds, size: dialSize, tablet: tablet)
                VStack(alignment: wide ? .leading : .center, spacing: tablet ? 22 : 16) {
                    if tablet {
                        Text(seconds == 0 ? "休息好了" : "休息一下")
                            .tracking(2).foregroundStyle(Ink.muted)
                    }
                    Text(tablet || seconds > 0 ? clockString(seconds) : "休息好了")
                        .scaledFont(tablet ? 160 : 48, weight: .light, relativeTo: .largeTitle).monospacedDigit()
                        .lineLimit(1).minimumScaleFactor(0.45)
                    Text("阿凝也伸个懒腰")
                        .font(tablet ? .title2 : .body)
                        .tracking(tablet ? 2 : 0)
                        .foregroundStyle(tablet ? Ink.text : Ink.muted)
                    if wide { restActions(finished: seconds == 0, tablet: true, horizontal: false) }
                }
                .frame(maxWidth: wide ? 460 : .infinity, alignment: wide ? .leading : .center)
                if !wide {
                    Spacer(minLength: 16)
                    restActions(finished: seconds == 0, tablet: tablet, horizontal: tablet)
                }
            }
            .onAppear { if seconds == 0 { endRest() } }
            .onChange(of: seconds) { if $0 == 0 { endRest() } }
        }
    }

    private func restDial(seconds: Int, size: CGFloat, tablet: Bool) -> some View {
        let progress = 1 - min(1, Double(seconds) / Double(max(1, prefs.breakMinutes * 60)))
        return ZStack {
            if tablet {
                Circle().fill(Ink.soft)
                Circle().strokeBorder(Ink.line, lineWidth: 4)
                Circle().trim(from: 0, to: progress)
                    .stroke(Ink.reportHeat[3], style: StrokeStyle(lineWidth: 4, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .accessibilityLabel("休息进度")
                    .accessibilityValue("\(Int(progress * 100))%")
            }
            fox(size: tablet ? size * 0.85 : size, breathing: true)
        }
        .frame(width: size, height: size)
    }

    private func restActions(finished: Bool, tablet: Bool, horizontal: Bool) -> some View {
        let layout = horizontal ? AnyLayout(HStackLayout(spacing: 14)) : AnyLayout(VStackLayout(spacing: 16))
        return layout {
            if tablet || finished {
                Button { dismiss() } label: {
                    Text("再学一轮").frame(minHeight: tablet ? 60 : 56)
                }
                .buttonStyle(StudyButton())
                .disabled(!finished)
                .opacity(finished ? 1 : 0.5)
            }
            if tablet || !finished {
                Button {
                    UIApplication.shared.isIdleTimerDisabled = false
                    dismiss()
                } label: {
                    Text("提前结束")
                        .frame(maxWidth: .infinity, minHeight: 56)
                        .background(Ink.card, in: Capsule())
                        .overlay(Capsule().strokeBorder(Ink.line))
                }
                .buttonStyle(.plain)
                .disabled(finished)
                .opacity(finished ? 0.5 : 1)
            }
        }
    }

    private func newTail(tablet: Bool, wide: Bool, width: CGFloat) -> some View {
        let layout = wide ? AnyLayout(HStackLayout(spacing: 48)) : AnyLayout(VStackLayout(spacing: tablet ? 28 : 12))
        return layout {
            if !wide { Spacer(minLength: 0) }
            if let settlement {
                let size = wide ? min(540, (width - 144) * 0.49) : min(tablet ? 620 : 300, width - 48)
                tailIllustration(settlement, size: max(1, size),
                                 tablet: tablet)
            }
            VStack(spacing: tablet ? 18 : 12) {
                if let settlement {
                    tailCaption(settlement, tablet: tablet, wide: wide)
                    let actions = tablet && !wide ? AnyLayout(HStackLayout(spacing: 14))
                        : AnyLayout(VStackLayout(spacing: tablet ? 18 : 12))
                    actions {
                        tailButton("收下纪念卡", height: tablet ? 60 : 56) { stage = .memoryCard }
                        if tablet || settlement.tailsAfter == 9 {
                            tailButton("去狐谱看看", secondary: tablet) {
                                dismiss()
                                openFoxBook()
                            }
                            .disabled(settlement.tailsAfter != 9)
                            .opacity(settlement.tailsAfter == 9 ? 1 : 0.5)
                        }
                    }
                    .padding(.top, tablet ? 18 : 8)
                }
                if tablet {
                    Button("完成") { dismiss() }
                        .frame(maxWidth: .infinity, minHeight: 52)
                        .foregroundStyle(Ink.color(0xA99D90))
                } else {
                    tailButton("完成") { dismiss() }
                }
            }
            .frame(maxWidth: wide ? 440 : .infinity)
        }
        .task {
            do {
                if !reduceMotion {
                    try await Task.sleep(nanoseconds: 200_000_000)
                    withAnimation(.easeOut(duration: 2.4)) { tailGlow = true }
                    try await Task.sleep(nanoseconds: 200_000_000)
                    withAnimation(.linear(duration: 1.8)) { tailGrowth = 1 }
                    try await Task.sleep(nanoseconds: 1_500_000_000)
                    withAnimation(.easeOut(duration: 0.8)) { showTailText = true }
                } else {
                    tailGrowth = 1
                    showTailText = true
                }
                StudyAudio.shared.ring(if: prefs.chime)
            } catch {
                // Leaving the celebration cancels its delayed sound.
            }
        }
    }

    private func tailIllustration(_ settlement: FocusSettlement, size: CGFloat, tablet: Bool) -> some View {
        ZStack {
            RadialGradient(colors: [Ink.color(0xCDAE73).opacity(0.16), .clear],
                           center: .center, startRadius: 0, endRadius: size / 2)
                .opacity(tailGlow ? 1 : 0)
                .accessibilityHidden(true)
            if tablet {
                Circle().fill(Ink.color(0x23201C))
                    .overlay(Circle().strokeBorder(Ink.color(0x3A342E)))
                    .frame(width: size * 0.78, height: size * 0.78)
            }
            AningFox(tails: settlement.tailsAfter, coat: prefs.coat, cushion: prefs.cushion,
                     ornament: prefs.ornament, dimmed: log.practice.dimmed,
                     growingFrom: settlement.tailsBefore, growthProgress: tailGrowth)
                .frame(width: tablet ? size * 0.72 : size)
        }
        .frame(width: size, height: size)
    }

    private func tailCaption(_ settlement: FocusSettlement, tablet: Bool, wide: Bool) -> some View {
        VStack(alignment: wide ? .leading : .center, spacing: tablet ? 18 : 10) {
            Text("第 \(tailNumber) 尾")
                .font(tablet ? .body : .footnote).tracking(tablet ? 4 : 6).foregroundStyle(Ink.color(0xCDAE73))
            Text("修得第\(tailNumber)尾")
                .scaledFont(tablet ? 64 : 30, weight: tablet ? .bold : .medium, relativeTo: tablet ? .largeTitle : .title)
                .tracking(tablet ? 8 : 4).lineLimit(1).minimumScaleFactor(0.5)
            Text("与阿凝静坐 \(Int((Double(log.practice.minutes) / 60).rounded())) 小时")
                .font(tablet ? .body : .footnote).foregroundStyle(Ink.color(0xA99D90))
            if tablet {
                HStack(spacing: 6) {
                    ForEach(1...9, id: \.self) { tail in
                        let color = tail < settlement.tailsAfter ? 0xEDE6DA : tail == settlement.tailsAfter ? 0xCDAE73 : 0x3A342E
                        Capsule().fill(Ink.color(color)).frame(height: 6)
                    }
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("已修得 \(settlement.tailsAfter) 尾")
            }
        }
        .frame(maxWidth: .infinity, alignment: wide ? .leading : .center)
        .opacity(showTailText ? 1 : 0)
        .accessibilityHidden(!showTailText)
    }

    private func tailButton(_ title: String, height: CGFloat = 56, secondary: Bool = false,
                            action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .fontWeight(.medium)
                .frame(maxWidth: .infinity, minHeight: height)
                .foregroundStyle(Ink.color(secondary ? 0xEDE6DA : 0x181614))
                .background(Ink.color(secondary ? 0x23201C : 0xEDE6DA), in: Capsule())
                .overlay(Capsule().strokeBorder(secondary ? Ink.color(0x3A342E) : .clear))
        }
    }

    private var tailNumber: String {
        String(PracticeRules.names[(settlement?.tailsAfter ?? 1) - 1].dropLast())
    }

    private func fox(size: CGFloat, open: Bool = false, breathing: Bool = false) -> some View {
        let count = PracticeRules.tails(hours: Double(log.practice.minutes) / 60, goal: prefs.goalHours)
        return AningFox(tails: count, coat: prefs.coat, cushion: prefs.cushion, ornament: prefs.ornament,
                        eyesOpen: open, dimmed: log.practice.dimmed, breathing: breathing).frame(width: size)
    }

    private var statusText: String {
        if clock.waiting {
            switch prefs.reminderTone {
            case "严格": return "请回到专注。计时已暂停。"
            case "幽默": return "阿凝睁眼了，等你回来。"
            default: return "你还在吗？"
            }
        }
        return !plan.cameraEnabled || reading == .unavailable ? "仅计时模式" : "阿凝陪你静坐中"
    }

    private func hintText(_ hint: PresenceQuality.Status) -> String {
        switch hint {
        case .unseen: return "阿凝还没看到你，把屏幕往正前方挪一点，让脸露出来"
        case .flicker: return "阿凝有点看不清你，屏幕正对脸会更准"
        case .stalled: return "阿凝暂时看不到画面，这段先照常计时"
        case .good: return ""
        }
    }

    private func start() {
        guard stage == .focus, scenePhase == .active else { return }
        UIApplication.shared.isIdleTimerDisabled = true
        wake()
    }

    @MainActor private func prepareCamera() async {
        guard preparingCamera else { return }
        #if DEBUG
        let needsPermission = plan.cameraEnabled && replay == nil
        #else
        let needsPermission = plan.cameraEnabled
        #endif
        if needsPermission { await FocusCamera.requestPermissionIfNeeded() }
        guard !Task.isCancelled else { return }
        preparingCamera = false
        nextCountAt = ProcessInfo.processInfo.systemUptime + 1
    }

    private func handlePhase(_ phase: ScenePhase) {
        if stage == .rest {
            if phase == .active { endRest() }
            UIApplication.shared.isIdleTimerDisabled = phase == .active && !restFinished
            return
        }
        guard stage == .focus else { return }
        if phase != .active {
            let inActiveFocus = countdown == 0 && !endConfirmation
            let allowBackground = inActiveFocus && prefs.allowBackgroundFocus
            if phase == .background && inActiveFocus {
                backgroundedAt = Date()
                backgroundedInContinueMode = allowBackground
                if allowBackground {
                    if plan.minutes > 0 && clock.remainingSeconds > 0 {
                        FocusNotification.scheduleFocusComplete(after: clock.remainingSeconds)
                        if prefs.noise != .off {
                            StudyAudio.shared.scheduleBackgroundStop(after: clock.remainingSeconds)
                        }
                    }
                }
            }
            wake()
            clock.pause()
            if !allowBackground || prefs.noise == .off {
                StudyAudio.shared.stop()
            }
            stopCamera()
            UIApplication.shared.isIdleTimerDisabled = false
        } else {
            FocusNotification.cancelFocusComplete()
            StudyAudio.shared.cancelBackgroundStop()
            if let backgroundedAt {
                let elapsed = max(0, Date().timeIntervalSince(backgroundedAt))
                let wasContinueMode = backgroundedInContinueMode
                self.backgroundedAt = nil
                self.backgroundedInContinueMode = false
                if wasContinueMode {
                    clock.advanceInBackground(seconds: elapsed)
                    monitor = PresenceMonitor()
                    if clock.finished {
                        finish()
                        return
                    }
                } else {
                    let seconds = Int(elapsed)
                    if seconds > 0 {
                        clock.recordSwitch()
                        let message = "刚才切出去 \(StudyRecord.duration(seconds))，这段不计入"
                        if !prefs.bgFocusHintShown {
                            prefs.bgFocusHintShown = true
                            bgFocusSwitchText = message
                            showBgFocusHint = true
                        } else {
                            displayNotice(message)
                        }
                    }
                }
            }
            UIApplication.shared.isIdleTimerDisabled = true
            if countdown == 0 {
                StudyAudio.shared.play(prefs.noise, allowBackground: prefs.allowBackgroundFocus)
                startCamera()
            } else {
                nextCountAt = ProcessInfo.processInfo.systemUptime + 1
            }
        }
    }

    private func tick() {
        guard scenePhase == .active, stage == .focus, !preparingCamera else { return }
        let now = ProcessInfo.processInfo.systemUptime
        if notice != nil && now >= noticeUntil { notice = nil }
        if countdown > 0 {
            guard now >= nextCountAt else { return }
            nextCountAt = now + 1
            countdown -= 1
            if countdown == 0 {
                wake()
                StudyAudio.shared.ring(if: prefs.chime)
                StudyAudio.shared.play(prefs.noise, allowBackground: prefs.allowBackgroundFocus)
                companion.focusStarted()
                lastInteractionPollAt = now
                startCamera()
            } else {
                UIImpactFeedbackGenerator(style: .light).impactOccurred()
            }
            return
        }
        if cameraRun != nil, let orientation = cameraWindow.current, orientation != captureOrientation {
            captureOrientation = orientation
            camera.setOrientation(orientation)
            // Until the capture queue applies the new orientation, keep timing without an old frame.
            observation = .starting
        }
        var cameraTime = now
        #if DEBUG
        if let frame = replay?.next(waitForAdvance: true) {
            observation = frame
            cameraTime = frame.capturedAt ?? now
        }
        #endif
        var presence = FocusClock.Presence.unverified
        if plan.cameraEnabled && reading != .unavailable {
            presence = monitor.evaluate(observation, at: cameraTime)
            updateQualityHint(at: cameraTime)
        }
        if let recovery = clock.update(at: cameraTime, presence: presence) {
            let duration = StudyRecord.duration(recovery.seconds)
            displayNotice(recovery.kind == .turned
                ? "转回来了，刚才看向别处 \(duration)，这段不计入"
                : "欢迎回来，刚才离开 \(duration)，这段不计入")
            wake()
        }
        if clock.waiting {
            companion.focusPaused(elapsedSeconds: Int(clock.focused))
        } else {
            companion.focusHeartbeat(elapsedSeconds: Int(clock.focused))
            if now - lastInteractionPollAt >= 30 {
                lastInteractionPollAt = now
                Task {
                    if let msg = await companion.pollLiveInteraction(), stage == .focus {
                        displayNotice(msg)
                    }
                }
            }
        }
        if clock.finished { finish() }
        else if !endConfirmation && !showBgFocusHint && !clock.waiting && hint == nil && now - lastTouch >= 10 { dimScreen() }
    }

    private func displayNotice(_ message: String) {
        notice = message
        var duration: TimeInterval = 3.5
        #if DEBUG
        if replay != nil { duration = 15 }
        #endif
        noticeUntil = ProcessInfo.processInfo.systemUptime + duration
    }

    private func updateQualityHint(at now: TimeInterval) {
        let status = monitor.status
        guard now - monitor.since >= 5 else { return }
        if status == .good { hint = nil; return }
        let shown = hintHistory[status, default: []]
        if hint == nil && shown.count < 2 && (shown.last.map { now - $0 >= 180 } ?? true) {
            hint = status
            hintHistory[status, default: []].append(now)
            wake()
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
        }
    }

    private func startCamera() {
        guard plan.cameraEnabled, cameraRun == nil else { return }
        #if DEBUG
        if replay != nil { return }
        #endif
        let id = UUID()
        cameraRun = id
        captureOrientation = cameraWindow.current ?? captureOrientation
        camera.start(id: id, orientation: captureOrientation) { sample in
            guard cameraRun == id else { return }
            if sample == .starting || sample == .interrupted { monitor = PresenceMonitor() }
            observation = sample
        }
    }

    private func stopCamera() {
        guard cameraRun != nil else { return }
        cameraRun = nil
        observation = .starting
        monitor = PresenceMonitor()
        hint = nil
        camera.stop()
    }

    private func finish() {
        guard stage == .focus else { return }
        wake()
        clock.pause()
        stopCamera()
        FocusNotification.cancelFocusComplete()
        StudyAudio.shared.stop()
        StudyAudio.shared.ring(if: prefs.chime)
        UIApplication.shared.isIdleTimerDisabled = false
        let completedAt = Date()
        companion.focusFinished(effectiveMinutes: Int(clock.focused) / 60)
        let day = log.calendar.dateComponents([.year, .month, .day], from: completedAt)
        let record = StudyRecord(subject: plan.subject, completedAt: completedAt, seconds: Int(clock.focused),
                                 reminders: clock.reminders, switches: clock.switches,
                                 distractionSeconds: Int(clock.distractionSeconds), studyDay: day)
        result = record
        sessionHadZeroPractice = log.practice.minutes == 0 && log.records.isEmpty
        stage = .done
        if record.seconds > 0 { save(record) }
    }

    private func save(_ record: StudyRecord) {
        do {
            settlement = try log.save(record, dailyGoal: prefs.dailyGoal, goalHours: prefs.goalHours)
            saveFailed = false
        } catch {
            SupportDiagnostics.record("保存专注记录失败")
            saveFailed = true
        }
    }

    private func beginRest() {
        restUntil = Date().addingTimeInterval(Double(prefs.breakMinutes * 60))
        restFinished = false
        UIApplication.shared.isIdleTimerDisabled = true
        stage = .rest
    }

    private func endRest() {
        guard stage == .rest, scenePhase == .active, !restFinished,
              let restUntil, restUntil <= .now else { return }
        restFinished = true
        UIApplication.shared.isIdleTimerDisabled = false
        StudyAudio.shared.ring(if: prefs.chime)
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
    }

    private func finishMilestone() {
        UIApplication.shared.isIdleTimerDisabled = false
        if grewTail {
            stage = .newTail
        } else { dismiss() }
    }

    private func requestEnd() {
        wake()
        if clock.focused < 300 {
            clock.dismissReminder()
            endConfirmation = true
        } else {
            finish()
        }
    }

    /// A regular, tappable alternative to the long-press gesture (P2-07).
    private func requestEndByButton() {
        wake()
        clock.dismissReminder()
        endConfirmation = true
    }

    private func confirmEnd() {
        endConfirmation = false
        if clock.focused < 300 { dismiss() } else { finish() }
    }

    private func continueFocus() {
        endConfirmation = false
        wake()
    }

    private func wake() {
        lastTouch = ProcessInfo.processInfo.systemUptime
        dimmed = false
        restoreBrightness()
    }

    private func dimScreen() {
        #if DEBUG
        guard !skipAutomaticDimming else { return }
        #endif
        guard !dimmed else { return }
        dimmed = true
        let scene = UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .first { $0.activationState == .foregroundActive }
        if let screen = scene?.screen, screen.brightness > 0.05 {
            dimmedDisplay = screen
            savedBrightness = screen.brightness
            screen.brightness = 0.05
        }
    }

    private func restoreBrightness() {
        if let screen = dimmedDisplay, let savedBrightness, abs(screen.brightness - 0.05) < 0.001 {
            screen.brightness = savedBrightness
        }
        dimmedDisplay = nil
        savedBrightness = nil
    }

    private func clockString(_ seconds: Int) -> String {
        String(format: "%02d:%02d", seconds / 60, seconds % 60)
    }
}

private struct SettlementMinuteCount: View, Animatable {
    var minutes: Double

    var animatableData: Double {
        get { minutes }
        set { minutes = newValue }
    }

    var body: some View { Text("\(Int(minutes.rounded()))") }
}

private struct Seal: View {
    let top: String
    let bottom: String

    var body: some View {
        VStack(spacing: 1) {
            Text(top)
            Text(bottom)
        }
        .scaledFont(21, weight: .black, relativeTo: .title3)
        .tracking(2)
        .foregroundStyle(Ink.color(0xC2462B))
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .overlay(RoundedRectangle(cornerRadius: 8).stroke(Ink.color(0xC2462B), lineWidth: 2.5))
        .rotationEffect(.degrees(-4))
        .accessibilityElement(children: .ignore)
    }
}

struct MemoryCardScreen: View {
    let artwork: MemoryCardArtwork
    let tablet: Bool
    let wide: Bool
    let finish: () -> Void
    @State private var photo: UIImage?
    @State private var saving = false
    @State private var message: String?

    var body: some View {
        let layout = wide ? AnyLayout(HStackLayout(spacing: 96)) : AnyLayout(VStackLayout(spacing: tablet ? 32 : 22))
        return layout {
            preview
            controls
        }
        .frame(maxWidth: .infinity)
        .task { if photo == nil { photo = artwork.render() } }
        .alert(message ?? "", isPresented: Binding(get: { message != nil }, set: { if !$0 { message = nil } })) {
            Button("好", role: .cancel) {}
        }
    }

    private var preview: some View {
        Group {
            if let photo {
                Image(uiImage: photo).resizable().scaledToFit()
                    .accessibilityLabel("修行纪念卡，\(artwork.dateLabel)，\(artwork.caption)")
                    .accessibilityIdentifier("memoryCardPreview")
            } else {
                artwork
            }
        }
        .frame(maxWidth: MemoryCardArtwork.width)
    }

    private var controls: some View {
        VStack(alignment: wide ? .leading : .center, spacing: 14) {
            if tablet {
                Text("一张纪念卡").font(.title.bold()).tracking(4)
                Text("每长出一条尾巴，阿凝都会留一张卡。可以存进相册，也可以发给一起备考的人。")
                    .font(.subheadline).foregroundStyle(Ink.color(0xA99D90))
                    .multilineTextAlignment(wide ? .leading : .center)
                    .padding(.bottom, 12)
            }
            let actions = wide ? AnyLayout(VStackLayout(spacing: 12)) : AnyLayout(HStackLayout(spacing: 12))
            actions {
                Button {
                    guard let photo, !saving else { return }
                    saving = true
                    Task { await save(photo) }
                } label: {
                    cardAction(saving ? "正在保存" : "保存图片", icon: "arrow.down.to.line")
                }
                .buttonStyle(.plain)
                .disabled(photo == nil || saving)
                if let photo {
                    let image = Image(uiImage: photo)
                    ShareLink(item: image, preview: SharePreview("修行纪念卡", image: image)) {
                        cardAction("分享", icon: "square.and.arrow.up")
                    }
                    .buttonStyle(.plain)
                    .disabled(saving)
                }
            }
            if photo == nil {
                Button("重新生成") { photo = artwork.render() }.frame(minHeight: 44)
            }
            Button(action: finish) {
                Text("完成").frame(maxWidth: .infinity, minHeight: 56)
                    .overlay(Capsule().strokeBorder(Ink.color(0xA99D90)))
            }
            .buttonStyle(.plain)
            .disabled(saving)
        }
        .frame(maxWidth: wide ? 300 : MemoryCardArtwork.width)
        .foregroundStyle(Ink.color(0xEDE6DA))
    }

    private func cardAction(_ title: String, icon: String) -> some View {
        Label(title, systemImage: icon)
            .frame(maxWidth: .infinity, minHeight: 56)
            .foregroundStyle(Ink.color(0x2A2521))
            .background(Ink.color(0xF3EDE3), in: Capsule())
    }

    @MainActor private func save(_ photo: UIImage) async {
        defer { saving = false }
        let access = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
        guard access == .authorized || access == .limited else {
            message = "没有获得保存权限"
            return
        }
        guard let data = photo.pngData() else {
            message = "保存失败，请重试"
            return
        }
        do {
            try await PHPhotoLibrary.shared().performChanges {
                let request = PHAssetCreationRequest.forAsset()
                request.addResource(with: .photo, data: data, options: nil)
            }
            message = "已保存到相册"
        } catch {
            message = "保存失败，请重试"
        }
    }
}

struct MemoryCardArtwork: View {
    static let width: CGFloat = 330
    let tails: Int
    let practiceMinutes: Int
    let date: Date
    let coat: String
    let cushion: String
    let ornament: String

    private var number: String { String(PracticeRules.names[tails - 1].dropLast()) }
    var caption: String { "与阿凝静坐\(Int((Double(practiceMinutes) / 60).rounded()))小时，修得第\(number)尾。" }
    var dateLabel: String {
        let parts = Calendar(identifier: .gregorian).dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d.%02d.%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top) {
                Text(dateLabel).font(.caption).tracking(1).foregroundStyle(Ink.color(0x6E645B))
                Spacer()
                Seal(top: "\(number)得", bottom: "尾第").frame(width: 66, height: 66)
                    .accessibilityLabel("得第\(number)尾")
            }
            AningFox(tails: tails, coat: coat, cushion: cushion, ornament: ornament)
                .frame(width: 210).frame(maxWidth: .infinity).padding(.top, -14)
            Text(caption).scaledFont(16, weight: .medium, relativeTo: .callout).lineSpacing(4)
            Rectangle().fill(Ink.color(0xE4DACB)).frame(height: 1).padding(.top, 16)
            HStack {
                Text("凝神").scaledFont(16, weight: .bold, relativeTo: .callout).tracking(4)
                Spacer()
                Text("和白狐一起静坐自习").font(.caption2).foregroundStyle(Ink.color(0x6E645B))
            }.padding(.top, 12)
        }
        .foregroundStyle(Ink.color(0x2A2521))
        .padding(.horizontal, 26)
        .padding(.top, 26)
        .padding(.bottom, 20)
        .frame(maxWidth: .infinity)
        .background(Ink.color(0xF3EDE3), in: RoundedRectangle(cornerRadius: 18))
        .environment(\.colorScheme, .light)
    }

    @MainActor func render() -> UIImage? {
        let renderer = ImageRenderer(content: frame(width: Self.width).environment(\.colorScheme, .light))
        renderer.scale = 3
        return renderer.uiImage
    }
}
