import Testing
@testable import GrimoireCore

@Suite struct BlockSyntaxTests {
    @Test func extractsLinksTagsRefs() {
        let p = BlockSyntax.parse("Met [[Jo Example]] about #planning and #[[Book ch 5]] see ((6721b0c4-1111-4222-8333-944455556666))")
        #expect(p.pageLinks == ["Jo Example"])
        #expect(p.tags == ["planning", "Book ch 5"])
        #expect(p.blockRefs == ["6721b0c4-1111-4222-8333-944455556666"])
    }

    @Test func extractsProperties() {
        let p = BlockSyntax.parse("Focaccia\ntotal-time:: 3h\nserves:: 8\nmood:: [[calm]], [[tired]]")
        #expect(p.properties == [
            PropertyLine(key: "total-time", value: "3h"),
            PropertyLine(key: "serves", value: "8"),
            PropertyLine(key: "mood", value: "[[calm]], [[tired]]"),
        ])
        #expect(p.pageLinks == ["calm", "tired"])
    }

    @Test func detectsTaskMarker() {
        #expect(BlockSyntax.parse("TODO call vet").task == .todo)
        #expect(BlockSyntax.parse("DOING x").task == .doing)
        #expect(BlockSyntax.parse("todo call").task == nil)
    }

    @Test func ignoresRefsInInlineCode() {
        let p = BlockSyntax.parse("`[[x]] #y` z")
        #expect(p.pageLinks.isEmpty && p.tags.isEmpty)
    }

    @Test func ignoresRefsInFencedCode() {
        let p = BlockSyntax.parse("```\n[[x]]\nk:: v\n```")
        #expect(p.pageLinks.isEmpty && p.properties.isEmpty)
    }

    @Test func hashInsideWordOrURLIsNotATag() {
        #expect(BlockSyntax.parse("C# and https://a.com/#frag").tags.isEmpty)
        #expect(BlockSyntax.parse("# Heading").tags.isEmpty)
    }

    @Test func replacingPageReferences() {
        let out = BlockSyntax.replacingPageReferences(in: "[[Old]] #Old #[[Old]] [[Older]]", from: "Old", to: "New")
        #expect(out == "[[New]] #New #[[New]] [[Older]]")
        let spaced = BlockSyntax.replacingPageReferences(in: "[[old]] #Old #[[Old]]", from: "Old", to: "New Name")
        #expect(spaced == "[[New Name]] #[[New Name]] #[[New Name]]")
        let code = BlockSyntax.replacingPageReferences(in: "`[[Old]]` [[Old]]", from: "Old", to: "New")
        #expect(code == "`[[Old]]` [[New]]")
    }

    @Test func spansCoverTheTextInOrder() {
        let text = "Met [[Jo Example]] about #planning, see ((6721B0C4-1111-4222-8333-944455556666)) end"
        let spans = BlockSyntax.spans(text)
        #expect(spans == [
            Span(kind: .text, text: "Met "),
            Span(kind: .link, text: "[[Jo Example]]", name: "Jo Example"),
            Span(kind: .text, text: " about "),
            Span(kind: .tag, text: "#planning", name: "planning"),
            Span(kind: .text, text: ", see "),
            Span(kind: .ref, text: "((6721B0C4-1111-4222-8333-944455556666))", name: "6721b0c4-1111-4222-8333-944455556666"),
            Span(kind: .text, text: " end"),
        ])
        #expect(spans.map(\.text).joined() == text)
    }

    @Test func spansLeaveCodeAndPlainTextWhole() {
        #expect(BlockSyntax.spans("") == [])
        #expect(BlockSyntax.spans("plain") == [Span(kind: .text, text: "plain")])
        #expect(BlockSyntax.spans("`[[not a link]]` #[[Book ch 5]]") == [
            Span(kind: .text, text: "`[[not a link]]` "),
            Span(kind: .tag, text: "#[[Book ch 5]]", name: "Book ch 5"),
        ])
    }
}
