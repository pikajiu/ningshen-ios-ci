import Photos
import SwiftUI

struct CompanionWeeklySheet: View {
    @ObservedObject var companion: CompanionCoordinator
    @Environment(\.dismiss) private var dismiss
    let myCoat: String
    let myTails: Int

    @State private var saveHint: String?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 20) {
                    if let summary = companion.weeklySummary {
                        posterCard(summary)
                        HStack(spacing: 12) {
                            Button {
                                UIPasteboard.general.string = "\(summary.shareCard.title)\n\(summary.shareCard.summary)\n（凝神 · 案前同桌）"
                                saveHint = "已复制周签文案"
                            } label: {
                                Text("复制文案")
                                    .frame(maxWidth: .infinity, minHeight: 48)
                                    .background(Ink.soft, in: RoundedRectangle(cornerRadius: 24))
                            }
                            .buttonStyle(.plain)

                            Button {
                                savePoster(summary)
                            } label: {
                                Text("保存海报")
                                    .frame(maxWidth: .infinity, minHeight: 48)
                                    .background(Ink.text, in: RoundedRectangle(cornerRadius: 24))
                                    .foregroundStyle(Ink.paper)
                            }
                            .buttonStyle(.plain)
                        }
                    } else {
                        ProgressView("正在汇聚本周共修…")
                            .padding(.vertical, 48)
                    }

                    if let saveHint {
                        Text(saveHint).font(.footnote).foregroundStyle(Ink.muted)
                    }
                }
                .padding(24)
            }
            .background(Ink.paper.ignoresSafeArea())
            .navigationTitle("双狐共修周签")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("关闭") { dismiss() }
                }
            }
            .task {
                await companion.loadWeeklySummary()
            }
        }
    }

    private func posterCard(_ summary: CompanionWeeklySummary) -> some View {
        VStack(spacing: 16) {
            Text(summary.shareCard.title)
                .scaledFont(20, weight: .bold, relativeTo: .title3)
            HStack(spacing: 18) {
                AningFox(tails: myTails, coat: myCoat, cushion: "none")
                    .frame(width: 96, height: 96)
                AningFox(tails: companion.partnerTails, coat: companion.partnerCoat, cushion: "none")
                    .frame(width: 96, height: 96)
            }
            Text("\(summary.totalMinutes) 分钟")
                .scaledFont(40, weight: .medium, relativeTo: .largeTitle)
                .monospacedDigit()
            Text("本周合力完成 \(summary.sharedRounds) 轮专注")
                .font(.subheadline)
                .foregroundStyle(Ink.muted)
            Text("仅展示双人合计，不包含单人明细、科目或邀请码")
                .font(.caption)
                .foregroundStyle(Ink.muted)
        }
        .padding(28)
        .frame(maxWidth: .infinity)
        .background(Ink.card, in: RoundedRectangle(cornerRadius: 24))
        .overlay(RoundedRectangle(cornerRadius: 24).stroke(Ink.line))
    }

    @MainActor
    private func savePoster(_ summary: CompanionWeeklySummary) {
        let renderer = ImageRenderer(content: posterCard(summary).frame(width: 340).padding(20).background(Ink.paper))
        renderer.scale = 3
        guard let image = renderer.uiImage else {
            saveHint = "生成海报失败，请稍后重试"
            return
        }
        PHPhotoLibrary.requestAuthorization(for: .addOnly) { status in
            DispatchQueue.main.async {
                guard status == .authorized || status == .limited else {
                    saveHint = "请在系统设置中允许添加照片权限"
                    return
                }
                UIImageWriteToSavedPhotosAlbum(image, nil, nil, nil)
                saveHint = "已保存到相册"
            }
        }
    }
}
