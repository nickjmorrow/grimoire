import Foundation
import GrimoireCore

func pageDict(_ p: Page) -> [String: Any] {
    ["id": p.id, "title": p.title, "kind": p.kind.rawValue, "journalDate": p.journalDate as Any? ?? NSNull(),
     "favorite": p.favorite, "updatedAt": p.updatedAt]
}

/// Set once from `--spans`: block JSON then carries Core's parse, so clients draw blocks without their own parser.
nonisolated(unsafe) var includeSpans = false

func blockDict(_ n: BlockNode) -> [String: Any] {
    var d = flatBlockDict(n.block)
    if !n.children.isEmpty { d["children"] = n.children.map(blockDict) }
    return d
}

func flatBlockDict(_ b: Block) -> [String: Any] {
    var d: [String: Any] = ["id": b.id, "pageId": b.pageId, "parentId": b.parentId as Any? ?? NSNull(), "text": b.text,
                            "author": b.author.rawValue]
    guard includeSpans else { return d }
    let parsed = BlockSyntax.parse(b.text)
    d["spans"] = BlockSyntax.spans(b.text).map { s in
        var span: [String: Any] = ["kind": s.kind.rawValue, "text": s.text]
        if let name = s.name { span["name"] = name }
        return span
    }
    d["properties"] = parsed.properties.map { ["key": $0.key, "value": $0.value] }
    if let task = parsed.task { d["task"] = task.rawValue }
    return d
}

func printJSON(_ value: Any) {
    let data = (try? JSONSerialization.data(withJSONObject: value, options: [.sortedKeys, .withoutEscapingSlashes])) ?? Data("null".utf8)
    print(String(decoding: data, as: UTF8.self))
}

func outline(_ nodes: [BlockNode], depth: Int = 0) -> String {
    nodes.map { n in
        let pad = String(repeating: "  ", count: depth)
        let lines = n.block.text.components(separatedBy: "\n")
        var s = pad + "- " + lines[0] + "  [\(n.block.id)]\n"
        for l in lines.dropFirst() { s += pad + "  " + l + "\n" }
        return s + outline(n.children, depth: depth + 1)
    }.joined()
}

func eprint(_ s: String) { FileHandle.standardError.write(Data((s + "\n").utf8)) }
