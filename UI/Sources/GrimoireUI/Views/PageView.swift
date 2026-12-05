import GrimoireCore
import SharedUI
import SwiftUI

struct PageView: View {
    let store: GraphStore
    let pageID: String
    @State private var draftTitle = ""
    @FocusState private var titleFocused: Bool

    var body: some View {
        let page = store.page(id: pageID)
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                if let page {
                    if page.kind == .journal {
                        Text(page.journalDate.flatMap(JournalDate.init(iso:))?.longTitle ?? page.title)
                            .pageTitleFont(store.theme).foregroundStyle(ThemeColor.text)
                            .padding(.bottom, Space.m)
                    } else {
                        TextField("Untitled", text: $draftTitle, axis: .vertical)
                            .lineLimit(1...4)
                            .textFieldStyle(.plain).focused($titleFocused)
                            .onChange(of: draftTitle) { _, v in
                                // A vertical-axis field takes Return as a newline; titles are one line, so Return commits instead.
                                guard v.contains("\n") else { return }
                                draftTitle = v.replacingOccurrences(of: "\n", with: " ").trimmingCharacters(in: .whitespaces)
                                commitTitle(page); titleFocused = false
                            }
                            .pageTitleFont(store.theme).foregroundStyle(ThemeColor.text)
                            .padding(.bottom, Space.m)
                            .onSubmit { commitTitle(page) }
                            .onChange(of: titleFocused) { _, focused in if !focused { commitTitle(page) } }
                            .onAppear { draftTitle = page.title }
                    }
                    CardsBar(store: store, pageID: pageID)
                    PageEditor(store: store, pageID: pageID, journal: page.journalDate.flatMap(JournalDate.init(iso:)), overhang: Space.xl)
                    ReferencesView(store: store, pageID: pageID)
                } else {
                    EmptyState("This page no longer exists", systemImage: "doc.questionmark", message: "It was deleted here or on another device.").padding(.top, 40)
                }
            }
            .readingCard(compact: store.compact)
            .readingColumn(compact: store.compact)
        }
        .calmScroll()
        #if os(iOS)
        .scrollDismissesKeyboard(.interactively)
        #endif
    }

    private func commitTitle(_ page: Page) {
        let t = draftTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty, t != page.title else { draftTitle = page.title; return }
        if !store.rename(pageID: pageID, to: t) { draftTitle = page.title }
    }
}
