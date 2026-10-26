import Foundation
import GrimoireCore
import Testing
@testable import GrimoireUI

/// Notes can be jotted on a day ahead of today; the journals page must still read newest first.
@Suite struct JournalsOrderTests {
    @Test func daysAfterTodaySitAboveItAndEarlierDaysBelow() throws {
        let g = try Graph(folder: FileManager.default.temporaryDirectory.appendingPathComponent("order-\(UUID().uuidString)"), device: "t")
        for d in ["2026-10-24", "2026-10-25", "2026-10-26", "2026-10-27", "2026-10-28"] {
            let id = try g.ensureJournal(JournalDate(iso: d)!, author: .me)
            try g.perform([.insertBlock(id: "b-\(d)", pageID: id, parentID: nil, orderKey: "V", text: "x")], author: .me)
        }
        let (later, earlier) = JournalsView.split(try g.journals(before: nil, limit: 14), around: JournalDate(iso: "2026-10-26")!)
        #expect(later.map(\.date.iso) == ["2026-10-28", "2026-10-27"])
        #expect(earlier.map(\.date.iso) == ["2026-10-25", "2026-10-24"])
    }
}
