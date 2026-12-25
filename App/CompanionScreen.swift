import SwiftUI

struct CompanionScreen: View {
    @ObservedObject var companion: CompanionCoordinator
    @ObservedObject var log: StudyLog
    var prefs = AppPreferences()

    @State private var nicknameInput = ""
    @State private var inviteNote = ""
    @State private var inputCode = ""
    @State private var recoverInput = ""
    @State private var showRecoverForm = false
    @State private var showOriginEditor = false
    @State private var showWeeklySheet = false
    @State private var showReportSheet = false
    @State private var reportReason: CompanionReportReason = .harassment
    @State private var reportNote = ""
    @State private var showDeleteConfirm = false
    @State private var showLeaveConfirm = false

    private var myTails: Int {
        PracticeRules.tails(hours: Double(log.practice.minutes) / 60, goal: prefs.goalHours)
    }

    var body: some View {
        StudyPage("案前同桌", detail: true, contentWidth: 660, scrolls: true, headerAccessory: {
            if companion.isLoggedIn {
                governanceMenu
            }
        }) {
            VStack(spacing: 16) {
                if let message = companion.statusMessage, !message.isEmpty {
                    Text(message)
                        .font(.footnote)
                        .foregroundStyle(Ink.text)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(12)
                        .background(Ink.soft, in: RoundedRectangle(cornerRadius: 12))
                        .accessibilityIdentifier("companionStatusBanner")
                }

                if let recoveryCode = companion.pendingRecoveryCode {
                    recoveryCard(code: recoveryCode)
                }

                if !companion.isLoggedIn {
                    consentView
                } else if companion.paired {
                    pairedView
                } else {
                    unpairedView
                }
            }
        }
        .onAppear {
            if nicknameInput.isEmpty {
                nicknameInput = companion.nickname.isEmpty ? prefs.foxName : companion.nickname
            }
            if let code = companion.pendingInviteCode, CompanionProtocol.isValidInviteCode(code) {
                inputCode = code
                companion.pendingInviteCode = nil
                if companion.isLoggedIn && !companion.paired {
                    Task { await companion.previewInvite(code: code) }
                }
            }
            if companion.isLoggedIn {
                Task { await companion.refresh() }
            }
        }
        .sheet(isPresented: $showWeeklySheet) {
            CompanionWeeklySheet(
                companion: companion,
                myCoat: prefs.coat,
                myTails: myTails
            )
        }
        .sheet(isPresented: $showReportSheet) {
            reportSheet
        }
        .confirmationDialog("确认退出当前同桌空间吗？", isPresented: $showLeaveConfirm, titleVisibility: .visible) {
            Button("退出并重新配对", role: .destructive) {
                Task { await companion.leaveSpace() }
            }
            Button("取消", role: .cancel) {}
        }
        .confirmationDialog("确认注销同桌账号吗？将立即清除令牌、恢复码、身份绑定与实时状态。",
                            isPresented: $showDeleteConfirm, titleVisibility: .visible) {
            Button("确认注销", role: .destructive) {
                Task { await companion.deleteAccount() }
            }
            Button("取消", role: .cancel) {}
        }
    }

    private func recoveryCard(code: String) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("请妥善保存一次性恢复码")
                .font(.headline)
            Text(code)
                .scaledFont(24, weight: .bold, relativeTo: .title2)
                .monospacedDigit()
                .tracking(2)
                .textSelection(.enabled)
                .accessibilityIdentifier("companionRecoveryCode")
            Text("换机或重装后可凭此恢复码找回同桌账号；找回后将自动轮换为新码。")
                .font(.caption)
                .foregroundStyle(Ink.muted)
            HStack(spacing: 10) {
                Button {
                    UIPasteboard.general.string = code
                    companion.statusMessage = "已复制恢复码"
                } label: {
                    Text("复制恢复码")
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .background(Ink.text, in: RoundedRectangle(cornerRadius: 22))
                        .foregroundStyle(Ink.paper)
                }
                .buttonStyle(.plain)

                Button {
                    companion.dismissRecoveryCode()
                } label: {
                    Text("我已记好")
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .background(Ink.soft, in: RoundedRectangle(cornerRadius: 22))
                }
                .buttonStyle(.plain)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Ink.card, in: RoundedRectangle(cornerRadius: 20))
        .overlay(RoundedRectangle(cornerRadius: 20).stroke(Ink.gold, lineWidth: 1))
    }

    private var consentView: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("邀一位熟人，安静并坐")
                .scaledFont(22, weight: .bold, relativeTo: .title2)
            Text("「案前同桌」为可选联网功能。在你明确同意并开启前，应用不会发起任何网络请求；单人专注、白噪音、报告与装扮始终离线免费。")
                .font(.subheadline)
                .foregroundStyle(Ink.muted)

            VStack(alignment: .leading, spacing: 8) {
                Label("免短信开启：生成匿名设备凭证 + 一次性恢复码", systemImage: "key")
                Label("仅同步昵称、毛色/尾数、在线或专注状态与本轮时长", systemImage: "person.2")
                Label("心跳超过 2 分钟自动离线，不伪造正在专注", systemImage: "clock")
                Label("摄像头画面、切屏记录、科目与学习明细永不离机", systemImage: "lock.shield")
                Label("随时可关闭共享、退出空间或一键注销联网数据", systemImage: "trash")
            }
            .font(.footnote)
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Ink.soft, in: RoundedRectangle(cornerRadius: 14))

            DisclosureGroup("仅用于内测：服务地址设置", isExpanded: $showOriginEditor) {
                TextField("https://companion.example.com", text: $companion.originText)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .keyboardType(.URL)
                    .padding(12)
                    .background(Ink.soft, in: RoundedRectangle(cornerRadius: 12))
                    .padding(.top, 8)
            }
            .font(.caption)
            .foregroundStyle(Ink.muted)

            Button {
                Task {
                    await companion.agreeAndCreateGuest(
                        nickname: nicknameInput.isEmpty ? prefs.foxName : nicknameInput,
                        coat: prefs.coat,
                        tails: myTails
                    )
                }
            } label: {
                Text(companion.isBusy ? "正在开启…" : "同意并开启同桌空间")
                    .font(.body.weight(.medium))
                    .frame(maxWidth: .infinity, minHeight: 48)
                    .background(Ink.text, in: RoundedRectangle(cornerRadius: 24))
                    .foregroundStyle(Ink.paper)
            }
            .buttonStyle(.plain)
            .disabled(companion.isBusy)
            .accessibilityIdentifier("companionAgreeButton")

            DisclosureGroup("已有恢复码？点此找回账号", isExpanded: $showRecoverForm) {
                VStack(spacing: 10) {
                    TextField("NS-XXXX-XXXX", text: $recoverInput)
                        .textInputAutocapitalization(.characters)
                        .autocorrectionDisabled()
                        .padding(12)
                        .background(Ink.soft, in: RoundedRectangle(cornerRadius: 12))
                    Button {
                        Task { await companion.agreeAndRecover(rawCode: recoverInput) }
                    } label: {
                        Text("同意并用恢复码找回")
                            .frame(maxWidth: .infinity, minHeight: 44)
                            .background(Ink.soft, in: RoundedRectangle(cornerRadius: 22))
                    }
                    .buttonStyle(.plain)
                    .disabled(companion.isBusy)
                }
                .padding(.top, 8)
            }
            .font(.footnote)
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Ink.card, in: RoundedRectangle(cornerRadius: 24))
    }

    private var unpairedView: some View {
        VStack(spacing: 14) {
            VStack(alignment: .leading, spacing: 12) {
                Text("我的同桌名片").font(.headline)
                HStack(spacing: 12) {
                    AningFox(tails: myTails, coat: prefs.coat, cushion: prefs.cushion, ornament: prefs.ornament)
                        .frame(width: 72, height: 72)
                    VStack(spacing: 8) {
                        TextField("展示昵称（1–24 字）", text: $nicknameInput)
                            .padding(10)
                            .background(Ink.soft, in: RoundedRectangle(cornerRadius: 12))
                        Button {
                            Task {
                                await companion.syncProfile(
                                    nickname: nicknameInput.isEmpty ? prefs.foxName : nicknameInput,
                                    coat: prefs.coat,
                                    tails: myTails
                                )
                            }
                        } label: {
                            Text("同步昵称与毛色")
                                .font(.footnote.weight(.medium))
                                .frame(maxWidth: .infinity, minHeight: 44)
                                .background(Ink.soft, in: RoundedRectangle(cornerRadius: 22))
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .padding(16)
            .background(Ink.card, in: RoundedRectangle(cornerRadius: 20))

            VStack(alignment: .leading, spacing: 12) {
                Text("邀请一位熟人").font(.headline)
                Text("鸿蒙与 iOS 用户可互相配对，一组最多两人。邀请码 10 分钟内有效且仅限单次使用。")
                    .font(.caption).foregroundStyle(Ink.muted)
                TextField("可选留言（如：今晚一起背单词）", text: $inviteNote)
                    .padding(10)
                    .background(Ink.soft, in: RoundedRectangle(cornerRadius: 12))

                if let invite = companion.createdInvite {
                    VStack(spacing: 8) {
                        Text(invite.code)
                            .scaledFont(32, weight: .bold, relativeTo: .largeTitle)
                            .monospacedDigit()
                            .tracking(6)
                        Text("请在 10 分钟内分享给对方").font(.caption).foregroundStyle(Ink.muted)
                        HStack(spacing: 10) {
                            Button {
                                UIPasteboard.general.string = "来「凝神」做我的案前同桌吧！输入邀请码 \(invite.code)（10 分钟内有效），或点开 ningshen://companion?code=\(invite.code)"
                                companion.statusMessage = "已复制邀请文案"
                            } label: {
                                Text("复制邀请文案")
                                    .frame(maxWidth: .infinity, minHeight: 44)
                                    .background(Ink.text, in: RoundedRectangle(cornerRadius: 22))
                                    .foregroundStyle(Ink.paper)
                            }
                            .buttonStyle(.plain)
                            Button {
                                Task { await companion.revokeInvite() }
                            } label: {
                                Text("撤销")
                                    .padding(.horizontal, 18)
                                    .frame(minHeight: 44)
                                    .background(Ink.card, in: RoundedRectangle(cornerRadius: 22))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(14)
                    .frame(maxWidth: .infinity)
                    .background(Ink.soft, in: RoundedRectangle(cornerRadius: 16))
                } else {
                    Button {
                        Task { await companion.createInvite(note: inviteNote) }
                    } label: {
                        Text("生成 6 位邀请码")
                            .frame(maxWidth: .infinity, minHeight: 48)
                            .background(Ink.text, in: RoundedRectangle(cornerRadius: 24))
                            .foregroundStyle(Ink.paper)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(16)
            .background(Ink.card, in: RoundedRectangle(cornerRadius: 20))

            VStack(alignment: .leading, spacing: 12) {
                Text("输入搭子的邀请码").font(.headline)
                HStack(spacing: 10) {
                    TextField("6 位数字", text: $inputCode)
                        .keyboardType(.numberPad)
                        .padding(10)
                        .background(Ink.soft, in: RoundedRectangle(cornerRadius: 12))
                    Button {
                        Task { await companion.previewInvite(code: inputCode) }
                    } label: {
                        Text("预览")
                            .padding(.horizontal, 18)
                            .frame(minHeight: 44)
                            .background(Ink.soft, in: RoundedRectangle(cornerRadius: 22))
                    }
                    .buttonStyle(.plain)
                }

                if let preview = companion.invitePreview {
                    HStack(spacing: 12) {
                        AningFox(tails: preview.inviterFoxTails, coat: preview.inviterFoxCoat, cushion: "none")
                            .frame(width: 56, height: 56)
                        VStack(alignment: .leading, spacing: 4) {
                            Text(preview.inviterNickname).font(.body.weight(.medium))
                            if !preview.note.isEmpty {
                                Text(preview.note).font(.caption).foregroundStyle(Ink.muted)
                            }
                        }
                        Spacer()
                        Button {
                            Task { await companion.claimInvite(code: inputCode) }
                        } label: {
                            Text("确认入座")
                                .padding(.horizontal, 16)
                                .frame(minHeight: 44)
                                .background(Ink.text, in: RoundedRectangle(cornerRadius: 22))
                                .foregroundStyle(Ink.paper)
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(12)
                    .background(Ink.soft, in: RoundedRectangle(cornerRadius: 16))
                }
            }
            .padding(16)
            .background(Ink.card, in: RoundedRectangle(cornerRadius: 20))
        }
    }

    private var pairedView: some View {
        let nowMs = Int64(Date().timeIntervalSince1970 * 1000)
        let partnerState = companion.effectivePartnerState
        return VStack(spacing: 14) {
            VStack(spacing: 12) {
                if companion.entitlementStatus == "dormant" {
                    Text("当前共修权益已休眠，单人专注与历史周签仍可正常使用")
                        .font(.footnote)
                        .foregroundStyle(Ink.accent)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(12)
                        .background(Ink.soft, in: RoundedRectangle(cornerRadius: 12))
                }
                HStack(spacing: 12) {
                    VStack(spacing: 6) {
                        AningFox(tails: myTails, coat: prefs.coat, cushion: prefs.cushion, ornament: prefs.ornament, breathing: true)
                            .frame(width: 112, height: 112)
                        Text(companion.nickname.isEmpty ? prefs.foxName : companion.nickname)
                            .font(.subheadline.weight(.medium))
                        Text("\(myTails) 尾 · 我方")
                            .font(.caption).foregroundStyle(Ink.muted)
                    }
                    .frame(maxWidth: .infinity)

                    VStack(spacing: 6) {
                        AningFox(
                            tails: companion.partnerTails,
                            coat: companion.partnerCoat,
                            cushion: "none",
                            dimmed: partnerState == "offline" || partnerState == "dormant",
                            breathing: partnerState == "focusing"
                        )
                        .frame(width: 112, height: 112)
                        Text(companion.partnerNickname.isEmpty ? "同桌" : companion.partnerNickname)
                            .font(.subheadline.weight(.medium))
                        Text(CompanionProtocol.partnerStateLabel(state: partnerState, elapsedSeconds: companion.partnerElapsed))
                            .font(.caption).foregroundStyle(Ink.muted)
                    }
                    .frame(maxWidth: .infinity)
                }
                Text(CompanionProtocol.formatUpdatedAgo(updatedAtMs: companion.partnerUpdatedAtMs, nowMs: nowMs))
                    .font(.caption).foregroundStyle(Ink.muted)
            }
            .padding(20)
            .background(Ink.card, in: RoundedRectangle(cornerRadius: 24))

            VStack(alignment: .leading, spacing: 10) {
                Text("轻声互动（无自由文本）").font(.footnote).foregroundStyle(Ink.muted)
                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
                    ForEach(CompanionInteractionType.allCases) { item in
                        Button {
                            Task { await companion.sendInteraction(item) }
                        } label: {
                            Text(item.label)
                                .font(.subheadline.weight(.medium))
                                .frame(maxWidth: .infinity, minHeight: 48)
                                .background(Ink.soft, in: RoundedRectangle(cornerRadius: 16))
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .padding(16)
            .background(Ink.card, in: RoundedRectangle(cornerRadius: 20))

            Button {
                showWeeklySheet = true
            } label: {
                Text("查看双狐共修周签")
                    .font(.body.weight(.medium))
                    .frame(maxWidth: .infinity, minHeight: 48)
                    .background(Ink.text, in: RoundedRectangle(cornerRadius: 24))
                    .foregroundStyle(Ink.paper)
            }
            .buttonStyle(.plain)
        }
    }

    private var governanceMenu: some View {
        Menu {
            if companion.paired {
                Toggle("向同桌共享状态", isOn: Binding(
                    get: { companion.sharingEnabled },
                    set: { value in Task { await companion.updatePreferences(sharingEnabled: value) } }
                ))
                Menu("接收互动方式") {
                    ForEach(CompanionInteractionMode.allCases) { mode in
                        Button {
                            Task { await companion.updatePreferences(interactionMode: mode) }
                        } label: {
                            if companion.interactionMode == mode {
                                Label(mode.label, systemImage: "checkmark")
                            } else {
                                Text(mode.label)
                            }
                        }
                    }
                }
                Button("退出换搭子") { showLeaveConfirm = true }
                Button("拉黑同桌", role: .destructive) { Task { await companion.blockPartner() } }
                Button("举报不当行为") { showReportSheet = true }
                Divider()
            }
            Button("注销同桌账号", role: .destructive) { showDeleteConfirm = true }
        } label: {
            Image(systemName: "ellipsis.circle")
                .font(.title3)
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .accessibilityLabel("同桌隐私与安全菜单")
    }

    private var reportSheet: some View {
        NavigationStack {
            Form {
                Section("举报原因（不会附带任何学习明细）") {
                    Picker("原因", selection: $reportReason) {
                        ForEach(CompanionReportReason.allCases) { reason in
                            Text(reason.label).tag(reason)
                        }
                    }
                    TextField("可选补充说明（最多 300 字）", text: $reportNote, axis: .vertical)
                        .lineLimit(3...6)
                }
                Section {
                    Button("提交举报") {
                        Task {
                            await companion.reportPartner(reason: reportReason, note: reportNote)
                            reportNote = ""
                            showReportSheet = false
                        }
                    }
                }
            }
            .navigationTitle("举报同桌")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { showReportSheet = false }
                }
            }
        }
    }
}
