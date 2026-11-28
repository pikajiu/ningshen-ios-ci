import SwiftUI

struct PolicyScreen: View {
    private struct DocumentAnchor: Hashable { let line: Int }
    let title: String
    private let lines: [String]
    @State private var selection: Int?

    init(title: String, document: String) {
        self.title = title
        if let url = Bundle.main.url(forResource: document, withExtension: "md"),
           let markdown = try? String(contentsOf: url, encoding: .utf8) {
            var documentLines = markdown.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: "\n")
            if let titleLine = documentLines.firstIndex(where: { $0.hasPrefix("# ") }) {
                documentLines.remove(at: titleLine)
            }
            lines = documentLines
        } else {
            lines = []
        }
    }

    private var headings: [Int] { lines.indices.filter { lines[$0].hasPrefix("## ") } }

    var body: some View {
        GeometryReader { geometry in
            let tablet = geometry.size.width >= 700
            let wide = geometry.size.width >= 900 && geometry.size.width > geometry.size.height
            ScrollViewReader { reader in
                StudyPage(title, detail: true, contentWidth: wide ? 1080 : tablet ? 780 : 620,
                          scrolls: !tablet, headerAccessory: { EmptyView() }) {
                    if lines.isEmpty {
                        Text("暂时无法读取文档，请返回后重试").studyCard()
                    } else if wide {
                        HStack(alignment: .top, spacing: 32) {
                            ScrollView {
                                VStack(spacing: 4) {
                                    ForEach(headings, id: \.self) { heading in
                                        headingButton(heading, reader: reader, wide: true)
                                    }
                                }
                            }
                            .scrollIndicators(.hidden)
                            .frame(width: min(270, geometry.size.width * 0.24))
                            scrollableDocument
                        }
                    } else if tablet {
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 168), spacing: 8)], spacing: 8) {
                            ForEach(headings, id: \.self) { heading in
                                headingButton(heading, reader: reader, wide: false)
                            }
                        }
                        scrollableDocument
                    } else {
                        documentContent(tablet: false)
                    }
                }
            }
        }
    }

    private func headingButton(_ index: Int, reader: ScrollViewProxy, wide: Bool) -> some View {
        Button {
            selection = index
            withAnimation { reader.scrollTo(DocumentAnchor(line: index), anchor: .top) }
        } label: {
            Text(lines[index].dropFirst(3))
                .font(.subheadline)
                .multilineTextAlignment(wide ? .leading : .center)
                .foregroundStyle(selection == index ? Ink.paper : Ink.text)
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .frame(maxWidth: .infinity, minHeight: 48, alignment: wide ? .leading : .center)
                .background(selection == index ? Ink.text : Ink.soft, in: RoundedRectangle(cornerRadius: 16))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selection == index ? .isSelected : [])
    }

    private var scrollableDocument: some View {
        ScrollView {
            documentContent(tablet: true).padding(36)
        }
        .scrollIndicators(.hidden)
        .background(Ink.card, in: RoundedRectangle(cornerRadius: 28))
        .clipShape(RoundedRectangle(cornerRadius: 28))
    }

    private func documentContent(tablet: Bool) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            ForEach(lines.indices, id: \.self) { index in
                documentLine(lines[index], tablet: tablet).id(DocumentAnchor(line: index))
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder private func documentLine(_ line: String, tablet: Bool) -> some View {
        if line.trimmingCharacters(in: .whitespaces).isEmpty {
            Color.clear.frame(height: 8).accessibilityHidden(true)
        } else if line.hasPrefix("## ") || line.hasPrefix("### ") {
            let section = line.hasPrefix("## ")
            let heading = String(line.dropFirst(section ? 3 : 4))
            Text(heading)
                .font(section ? (tablet ? .title2 : .title3) : .headline)
                .fontWeight(.semibold)
                .padding(.top, section ? 16 : 8)
                .padding(.bottom, 4)
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("policyDocumentHeading-\(heading)")
        } else if line.hasPrefix("- ") {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text("·").accessibilityHidden(true)
                Text(inlineMarkdown(String(line.dropFirst(2))))
            }
            .font(tablet ? .body : .subheadline)
            .lineSpacing(tablet ? 8 : 6)
            .fixedSize(horizontal: false, vertical: true)
        } else {
            Text(inlineMarkdown(line))
                .font(tablet ? .body : .subheadline)
                .lineSpacing(tablet ? 8 : 6)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func inlineMarkdown(_ line: String) -> AttributedString {
        (try? AttributedString(markdown: line, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace)))
            ?? AttributedString(line)
    }
}
