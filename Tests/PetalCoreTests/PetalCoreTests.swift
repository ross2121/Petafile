import XCTest
@testable import PetalCore

final class PetalCoreTests: XCTestCase {
    func tempDir() throws -> URL {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    func testKindDetection() {
        XCTAssertEqual(FileKind.detect(URL(fileURLWithPath: "/x/Screenshot 2026-01-01.png")), .screenshot)
        XCTAssertEqual(FileKind.detect(URL(fileURLWithPath: "/x/a.dmg")), .installer)
        XCTAssertEqual(FileKind.detect(URL(fileURLWithPath: "/x/New Recording 16.m4a")), .recording)
        XCTAssertEqual(FileKind.detect(URL(fileURLWithPath: "/x/a.pdf")), .pdf)
    }

    func testUnclearNames() {
        XCTAssertTrue(Namer.isUnclear("download (20)"))
        XCTAssertTrue(Namer.isUnclear("IMG_4100"))
        XCTAssertFalse(Namer.isUnclear("Nimbus Cloud Services Invoice 2026-10-02"))
    }

    func testSanitizeSpacesWordCommasButKeepsAmounts() {
        XCTAssertEqual(Namer.sanitize("Swiggy,Zomato Receipts ₹91,640.50"), "Swiggy, Zomato Receipts ₹91,640.50")
    }

    func testNoInventedDateWhenTitleNamesAYear() async {
        let url = URL(fileURLWithPath: "/tmp/scan0002.pdf")
        let text = "Government of India\nIncome Tax Department\nForm 16 Assessment Year 2026-27\nEmployee: A. Person\nGross salary: Rs 10,00,000"
        let fileDate = Calendar.current.date(from: DateComponents(year: 2026, month: 12, day: 28))!
        let naming = await Namer.name(url: url, kind: .pdf, text: text, fileDate: fileDate, style: NamingStyle())
        XCTAssertFalse(naming.name.contains("2026-12-28"), naming.name)
    }

    func testExtraction() {
        let text = "Nimbus Cloud Services, Inc.\nInvoice\nBill to: Someone\nSubtotal $120.00\nTotal due $138.80\nDate: 2026-10-02"
        let facts = Extractor.extract(text)
        XCTAssertEqual(facts.paper, .invoice)
        XCTAssertEqual(facts.amount, "138.80")
        XCTAssertEqual(facts.currencySymbol, "$")
        XCTAssertEqual(facts.sender, "Nimbus Cloud Services, Inc.")
        XCTAssertNotNil(facts.date)
    }

    func testRupeeAndIndianGrouping() {
        let facts = Extractor.extract("Western Power Distribution\nYour bill\nUnits consumed 120\nAmount payable ₹3,462.26")
        XCTAssertEqual(facts.amount, "3,462.26")
        XCTAssertEqual(facts.currencySymbol, "₹")
    }

    func testSortAndUndo() async throws {
        let dir = try tempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        try "Receipt\nDAILY BASKET\nTotal $12.50\n2026-11-09".write(to: dir.appendingPathComponent("download (1).txt"), atomically: true, encoding: .utf8)
        try Data([1, 2, 3]).write(to: dir.appendingPathComponent("a.dmg"))
        try Data([1, 2, 3]).write(to: dir.appendingPathComponent("b.dmg"))
        try FileManager.default.createDirectory(at: dir.appendingPathComponent("proj"), withIntermediateDirectories: true)
        FileManager.default.createFile(atPath: dir.appendingPathComponent("proj/Package.swift").path, contents: Data())
        try Data().write(to: dir.appendingPathComponent("movie.mp4.crdownload"))

        let history = History(storeURL: dir.appendingPathComponent("../\(UUID().uuidString).json").standardizedFileURL)
        let items = await Planner.plan(root: dir, settings: SortSettings())

        XCTAssertEqual(items.first { $0.oldName == "proj" }?.skipReason != nil, true)
        XCTAssertEqual(items.first { $0.oldName == "movie.mp4.crdownload" }?.skipReason != nil, true)
        XCTAssertEqual(items.first { $0.oldName == "b.dmg" }?.folderPath, "Duplicates")
        XCTAssertEqual(items.first { $0.oldName == "a.dmg" }?.folderPath, "Installers")

        let outcome = Mover.apply(items, root: dir, history: history)
        XCTAssertEqual(outcome.moved, 3)
        XCTAssertTrue(FileManager.default.fileExists(atPath: dir.appendingPathComponent("Installers/a.dmg").path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: dir.appendingPathComponent("Duplicates/b.dmg").path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: dir.appendingPathComponent("a.dmg").path))

        XCTAssertEqual(Mover.undoBatch(outcome.batchID, history: history), 3)
        XCTAssertTrue(FileManager.default.fileExists(atPath: dir.appendingPathComponent("a.dmg").path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: dir.appendingPathComponent("download (1).txt").path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: dir.appendingPathComponent("Installers").path))
    }
}
