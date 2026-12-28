import XCTest
import AppKit
import PDFKit
import AVFoundation
import CoreImage
@testable import PetalCore

func makeTempDir() throws -> URL {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    return dir
}

func setTimes(_ url: URL, daysAgo: Int) {
    let t = Date().addingTimeInterval(-Double(daysAgo) * 86_400).timeIntervalSince1970
    var times = [timeval(tv_sec: Int(t), tv_usec: 0), timeval(tv_sec: Int(t), tv_usec: 0)]
    utimes(url.path, &times)
}

func drawLines(_ lines: [String], size: CGSize = CGSize(width: 612, height: 792)) -> NSImage {
    let image = NSImage(size: size)
    image.lockFocus()
    NSColor.white.setFill()
    NSRect(origin: .zero, size: size).fill()
    var y = size.height - 80
    for line in lines {
        (line as NSString).draw(at: NSPoint(x: 50, y: y), withAttributes: [.font: NSFont.systemFont(ofSize: 22), .foregroundColor: NSColor.black])
        y -= 40
    }
    image.unlockFocus()
    return image
}

func writePNG(_ image: NSImage, to url: URL) throws {
    let rep = NSBitmapImageRep(data: image.tiffRepresentation!)!
    try rep.representation(using: .png, properties: [:])!.write(to: url)
}

func writeTextPDF(_ lines: [String], to url: URL) {
    var box = CGRect(x: 0, y: 0, width: 612, height: 792)
    let ctx = CGContext(url as CFURL, mediaBox: &box, nil)!
    ctx.beginPDFPage(nil)
    let gc = NSGraphicsContext(cgContext: ctx, flipped: false)
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = gc
    var y = 700.0
    for line in lines {
        (line as NSString).draw(at: NSPoint(x: 50, y: y), withAttributes: [.font: NSFont.systemFont(ofSize: 16)])
        y -= 28
    }
    NSGraphicsContext.restoreGraphicsState()
    ctx.endPDFPage()
    ctx.closePDF()
}

final class Phase2Tests: XCTestCase {
    func testUnchangedFileIsNotRenamedWithSuffix() throws {
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let file = dir.appendingPathComponent("Clean Name.xyz")
        try Data([1]).write(to: file)
        let item = PlanItem(url: file, kind: .other, paper: .unknown, newName: "Clean Name.xyz", folderPath: "", why: "")
        let history = History(storeURL: dir.appendingPathComponent("h.json"))
        let outcome = Mover.apply([item], root: dir, history: history)
        XCTAssertEqual(outcome.moved, 0)
        XCTAssertTrue(FileManager.default.fileExists(atPath: file.path))
    }

    func testAutoSortReactsToNewFile() async throws {
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let history = History(storeURL: dir.appendingPathComponent("../\(UUID().uuidString).json").standardizedFileURL)
        let sorter = AutoSorter(root: dir, settings: SortSettings(), history: history, watchDelay: 0.3)
        sorter.settleSeconds = 0
        let sorted = expectation(description: "sorted")
        sorter.onSorted = { entries in if !entries.isEmpty { sorted.fulfill() } }
        XCTAssertTrue(sorter.start())
        try await Task.sleep(nanoseconds: 600_000_000)
        try Data([9, 9, 9]).write(to: dir.appendingPathComponent("Tool.dmg"))
        await fulfillment(of: [sorted], timeout: 8)
        sorter.stop()
        XCTAssertTrue(FileManager.default.fileExists(atPath: dir.appendingPathComponent("Installers/Tool.dmg").path))
    }

    func testAutoSortSkipsFilesStillBeingWritten() async throws {
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let history = History(storeURL: dir.appendingPathComponent("../\(UUID().uuidString).json").standardizedFileURL)
        let sorter = AutoSorter(root: dir, settings: SortSettings(), history: history)
        sorter.settleSeconds = 60
        try Data([9]).write(to: dir.appendingPathComponent("Fresh.dmg"))
        let outcome = await sorter.runOnce()
        XCTAssertNil(outcome)
        XCTAssertTrue(FileManager.default.fileExists(atPath: dir.appendingPathComponent("Fresh.dmg").path))
    }

    func testCleanupFindsAndArchivesNeverDeletes() throws {
        let dir = try makeTempDir()
        let apps = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir); try? FileManager.default.removeItem(at: apps) }
        try FileManager.default.createDirectory(at: apps.appendingPathComponent("Zoom.app"), withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: dir.appendingPathComponent("Screenshots"), withIntermediateDirectories: true)

        let installer = dir.appendingPathComponent("Zoom-6.1.dmg"); try Data(count: 10).write(to: installer)
        let oldShot = dir.appendingPathComponent("Screenshots/Screenshot old.png"); try Data(count: 10).write(to: oldShot); setTimes(oldShot, daysAgo: 90)
        let newShot = dir.appendingPathComponent("Screenshots/Screenshot new.png"); try Data(count: 10).write(to: newShot)
        let stale = dir.appendingPathComponent("notes.txt"); try Data(count: 10).write(to: stale); setTimes(stale, daysAgo: 400)
        let big = dir.appendingPathComponent("big.bin"); try Data(count: 2_000_000).write(to: big)

        var thresholds = CleanupThresholds()
        thresholds.applicationsDirs = [apps]
        thresholds.largeBytes = 1_000_000
        let items = Cleanup.scan(root: dir, thresholds: thresholds)
        let byName = Dictionary(uniqueKeysWithValues: items.map { ($0.url.lastPathComponent, $0.kind) })
        XCTAssertEqual(byName["Zoom-6.1.dmg"], .installer)
        XCTAssertEqual(byName["Screenshot old.png"], .oldScreenshot)
        XCTAssertNil(byName["Screenshot new.png"])
        XCTAssertEqual(byName["notes.txt"], .stale)
        XCTAssertEqual(byName["big.bin"], .large)

        let history = History(storeURL: dir.appendingPathComponent("../\(UUID().uuidString).json").standardizedFileURL)
        let outcome = Cleanup.archive(items, root: dir, history: history)
        XCTAssertEqual(outcome.moved, 4)
        XCTAssertTrue(FileManager.default.fileExists(atPath: dir.appendingPathComponent("Old files/Installers/Zoom-6.1.dmg").path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: installer.path))

        let again = Cleanup.scan(root: dir, thresholds: thresholds)
        XCTAssertTrue(again.isEmpty)

        XCTAssertEqual(Mover.undoBatch(outcome.batchID, history: history), 4)
        XCTAssertTrue(FileManager.default.fileExists(atPath: installer.path))
    }

    func testQueryParsing() {
        let q = SearchIndex.parse("find my pdf invoices from last week")
        XCTAssertTrue(q.kinds.contains(.pdf))
        XCTAssertNotNil(q.range)
        XCTAssertTrue(q.terms.contains("invoices"))
        let k = SearchIndex.parse("flight to Tokyo")
        XCTAssertEqual(k.terms, ["flight", "tokyo"])
    }

    func testAskVerification() {
        XCTAssertTrue(Ask.verify(answer: "The trip cost $482.10.", against: ["Total due $482.10 thanks"]))
        XCTAssertFalse(Ask.verify(answer: "The trip cost $999.00.", against: ["Total due $482.10 thanks"]))
        XCTAssertTrue(Ask.verify(answer: "I could not find it.", against: ["x"]))
    }

    func testRealPDFAndImageEndToEnd() async throws {
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        writeTextPDF(["Nimbus Cloud Services", "Invoice", "Bill to: Youval", "Total due $138.80", "Date: 2026-10-02"], to: dir.appendingPathComponent("invoice.pdf"))
        try writePNG(drawLines(["DAILY BASKET", "Receipt", "Total $12.50", "2026-11-09"], size: CGSize(width: 800, height: 400)), to: dir.appendingPathComponent("IMG_4100.png"))
        let scanned = PDFDocument()
        scanned.insert(PDFPage(image: drawLines(["Western Power Distribution", "Your bill", "Amount payable $62.40", "2026-10-03"]))!, at: 0)
        scanned.write(to: dir.appendingPathComponent("download (20).pdf"))

        let items = await Planner.plan(root: dir, settings: SortSettings())
        let pdf = try XCTUnwrap(items.first { $0.oldName == "invoice.pdf" })
        let photo = try XCTUnwrap(items.first { $0.oldName == "IMG_4100.png" })
        let scan = try XCTUnwrap(items.first { $0.oldName == "download (20).pdf" })
        print("PDF  →", pdf.newName, "|", pdf.folderPath)
        print("IMG  →", photo.newName, "|", photo.folderPath)
        print("SCAN →", scan.newName, "|", scan.folderPath)
        XCTAssertTrue(pdf.newName.contains("138.80"), pdf.newName)
        XCTAssertTrue(pdf.newName.contains("2026-10-02"), pdf.newName)
        XCTAssertTrue(photo.newName.contains("12.50"), photo.newName)
        XCTAssertTrue(scan.newName.contains("62.40"), scan.newName)
        XCTAssertTrue(pdf.folderPath.hasPrefix("Finance"))
    }

    func testSearchByMeaning() async throws {
        let dir = try makeTempDir()
        let store = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir); try? FileManager.default.removeItem(at: store) }
        writeTextPDF(["ANA boarding pass", "Flight NH 211 from Los Angeles to Tokyo Haneda", "Seat 34A departure 2026-11-02"], to: dir.appendingPathComponent("Boarding pass.pdf"))
        writeTextPDF(["Pacific Gas and Electric", "Your electricity bill", "Amount due $88.10"], to: dir.appendingPathComponent("PG&E bill.pdf"))
        try "Recipe for banana bread: flour, sugar, bananas".write(to: dir.appendingPathComponent("recipe.txt"), atomically: true, encoding: .utf8)

        let index = SearchIndex(storeURL: store.appendingPathComponent("i.json"))
        await index.update(root: dir)
        XCTAssertEqual(index.docs.count, 3)

        let direct = index.search("flight to Tokyo")
        XCTAssertEqual(direct.first?.doc.name, "Boarding pass.pdf")
        let meaning = index.search("airplane trip to Japan")
        print("meaning hits:", meaning.map { "\($0.doc.name) \(String(format: "%.2f", $0.score))" })
        XCTAssertEqual(meaning.first?.doc.name, "Boarding pass.pdf")
        let power = index.search("how much was my electric bill")
        XCTAssertEqual(power.first?.doc.name, "PG&E bill.pdf")
        let kindFiltered = index.search("txt")
        XCTAssertTrue(kindFiltered.allSatisfy { $0.doc.kind != .pdf } || kindFiltered.isEmpty)

        let reloaded = SearchIndex(storeURL: store.appendingPathComponent("i.json"))
        XCTAssertEqual(reloaded.docs.count, 3)
    }
}

final class SpokenTitleTests: XCTestCase {
    func testShortFirstSentenceExtendsIntoNext() {
        XCTAssertEqual(Namer.spokenTitle("Backing list. For Tokyo. Passport and charger."), "Backing List For Tokyo")
        XCTAssertEqual(Namer.spokenTitle("Packing list for Tokyo. Passport, charger."), "Packing List For Tokyo")
        XCTAssertEqual(Namer.spokenTitle("Call the plumber about the leak in the kitchen tomorrow morning."), "Call The Plumber About The")
    }
}

final class QueryDateTests: XCTestCase {
    func testRelativeRanges() {
        let cal = Calendar.current
        let now = cal.date(from: DateComponents(year: 2026, month: 12, day: 14, hour: 12))!
        let week = SearchIndex.parse("pdf invoices from last week", now: now)
        XCTAssertNotNil(week.range)
        XCTAssertTrue(week.range!.contains(cal.date(from: DateComponents(year: 2026, month: 12, day: 8))!))
        XCTAssertFalse(week.range!.contains(now))
        XCTAssertEqual(week.terms, ["invoices"])

        let nov = SearchIndex.parse("bills in November", now: now)
        XCTAssertTrue(nov.range!.contains(cal.date(from: DateComponents(year: 2026, month: 11, day: 20))!))
        XCTAssertEqual(nov.terms, ["bills"])

        let older = SearchIndex.parse("tax papers december 2024", now: now)
        XCTAssertTrue(older.range!.contains(cal.date(from: DateComponents(year: 2024, month: 12, day: 5))!))

        let modal = SearchIndex.parse("files I may need", now: now)
        XCTAssertNil(modal.range)

        let days = SearchIndex.parse("screenshots last 3 days", now: now)
        XCTAssertNotNil(days.range)
        XCTAssertTrue(days.kinds.contains(.screenshot))
    }
}

final class NamingPolishTests: XCTestCase {
    func testOriginalIsKeptNotTheCopy() async throws {
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        for name in ["Setup.dmg", "Setup (1).dmg"] {
            try Data([7, 7, 7, 7]).write(to: dir.appendingPathComponent(name))
        }
        for name in ["Document copy.dmg", "Document.dmg"] {
            try Data([8, 8, 8, 8]).write(to: dir.appendingPathComponent(name))
        }
        try Data([1, 2]).write(to: dir.appendingPathComponent("Other.dmg"))
        let items = await Planner.plan(root: dir, settings: SortSettings())
        XCTAssertEqual(items.first { $0.oldName == "Document copy.dmg" }?.folderPath, "Duplicates")
        XCTAssertEqual(items.first { $0.oldName == "Document.dmg" }?.folderPath, "Installers")
        XCTAssertNil(items.first { $0.oldName == "Other.dmg" }?.duplicateOf)
        XCTAssertEqual(items.first { $0.oldName == "Setup (1).dmg" }?.folderPath, "Duplicates")
        XCTAssertEqual(items.first { $0.oldName == "Setup.dmg" }?.folderPath, "Installers")
    }

    func testDateKeptFromScreenshotNameAndNoDateOnInstallers() async throws {
        let style = NamingStyle()
        let shot = await Namer.name(url: URL(fileURLWithPath: "/x/Screenshot 2026-12-01 at 10.12.44.png"), kind: .screenshot, text: "", fileDate: Date(), style: style)
        XCTAssertEqual(shot.name, "Screenshot 2026-12-01.png")
        let dmg = await Namer.name(url: URL(fileURLWithPath: "/x/Setup (1).dmg"), kind: .installer, text: "", fileDate: Date(), style: style)
        XCTAssertEqual(dmg.name, "Setup.dmg")
    }
}

final class RulesTests: XCTestCase {
    func testParsesPlainWords() throws {
        let r = try XCTUnwrap(RuleParser.parse("Bank statements go in Finance, by year."))
        XCTAssertEqual(r.match.papers, [.bankStatement])
        XCTAssertEqual(r.folder, "Finance")
        XCTAssertTrue(r.byYear)

        let multi = try XCTUnwrap(RuleParser.parse("Invoices and receipts should go into Work/Billing"))
        XCTAssertEqual(Set(multi.match.papers), [.invoice, .receipt])
        XCTAssertEqual(multi.folder, "Work/Billing")
        XCTAssertFalse(multi.byYear)

        let sender = try XCTUnwrap(RuleParser.parse("Anything from Nimbus goes to the Clients folder"))
        XCTAssertEqual(sender.match.senders, ["nimbus"])
        XCTAssertEqual(sender.folder, "Clients")

        let kind = try XCTUnwrap(RuleParser.parse("screenshots move to Pictures/Shots"))
        XCTAssertEqual(kind.match.kinds, [.screenshot])

        let keyword = try XCTUnwrap(RuleParser.parse("mortgage papers go in Home"))
        XCTAssertEqual(keyword.match.keywords, ["mortgage paper"])

        XCTAssertNil(RuleParser.parse("this is not a rule"))
        XCTAssertNil(RuleParser.parse("invoices go in "))
    }

    func testRuleOverridesDefaultFolder() async throws {
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        writeTextPDF(["Nimbus Cloud Services", "Invoice", "Total due $138.80", "Date: 2026-10-02"], to: dir.appendingPathComponent("invoice.pdf"))
        var settings = SortSettings()
        settings.rules = [try XCTUnwrap(RuleParser.parse("Anything from Nimbus goes in Clients, by year"))]
        let items = await Planner.plan(root: dir, settings: settings)
        let item = try XCTUnwrap(items.first)
        XCTAssertEqual(item.folderPath, "Clients/2026")
        XCTAssertTrue(item.why.contains("Your rule"))

        settings.rules[0].enabled = false
        let off = await Planner.plan(root: dir, settings: settings)
        XCTAssertEqual(off.first?.folderPath, "Finance/2026")
    }

    func testLearnsFromManualMove() async throws {
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        writeTextPDF(["Nimbus Cloud Services", "Invoice", "Total due $138.80", "Date: 2026-10-02"], to: dir.appendingPathComponent("invoice.pdf"))
        let history = History(storeURL: dir.appendingPathComponent("../\(UUID().uuidString).json").standardizedFileURL)
        let items = await Planner.plan(root: dir, settings: SortSettings())
        Mover.apply(items, root: dir, history: history)
        let sortedPath = try XCTUnwrap(history.entries.first?.newPath)
        XCTAssertTrue(sortedPath.contains("Finance/2026"))

        XCTAssertTrue(Learner.detect(history: history, root: dir, known: []).isEmpty)

        let mine = dir.appendingPathComponent("Clients/Nimbus", isDirectory: true)
        try FileManager.default.createDirectory(at: mine, withIntermediateDirectories: true)
        try FileManager.default.moveItem(atPath: sortedPath, toPath: mine.appendingPathComponent(URL(fileURLWithPath: sortedPath).lastPathComponent).path)

        let learned = Learner.detect(history: history, root: dir, known: [])
        XCTAssertEqual(learned.count, 1)
        XCTAssertEqual(learned.first?.folder, "Clients/Nimbus")
        XCTAssertEqual(learned.first?.paper, .invoice)
        XCTAssertTrue(Learner.detect(history: history, root: dir, known: learned).isEmpty)

        writeTextPDF(["Acme Corp", "Invoice", "Total due $20.00", "Date: 2026-11-02"], to: dir.appendingPathComponent("download (3).pdf"))
        var settings = SortSettings()
        settings.learned = learned
        let next = await Planner.plan(root: dir, settings: settings)
        XCTAssertEqual(next.first { $0.oldName == "download (3).pdf" }?.folderPath, "Clients/Nimbus")
    }

    func testPlanFromSpecificFilesOnly() async throws {
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let a = dir.appendingPathComponent("IMG_1.png"), b = dir.appendingPathComponent("IMG_2.png")
        try writePNG(drawLines(["Receipt", "Total $5.00", "2026-01-05"], size: CGSize(width: 600, height: 300)), to: a)
        try writePNG(drawLines(["Receipt", "Total $9.00", "2026-01-06"], size: CGSize(width: 600, height: 300)), to: b)
        var settings = SortSettings()
        settings.naming.onlyUnclear = false
        let items = await Planner.plan(urls: [a], settings: settings)
        XCTAssertEqual(items.count, 1)
        XCTAssertTrue(items[0].newName.contains("5.00"))
    }
}

final class MediaTests: XCTestCase {
    func say(_ text: String, to url: URL) throws {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/say")
        p.arguments = ["-o", url.path, "--data-format=aac", text]
        try p.run()
        p.waitUntilExit()
    }

    func testTranscribesSpokenAudio() async throws {
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let file = dir.appendingPathComponent("New Recording 16.m4a")
        try say("Packing list for Tokyo. Passport, charger, and two jackets. Remember to book the airport train.", to: file)
        let transcript = await Transcriber.transcribe(file, kind: .recording)
        print("TRANSCRIPT:", transcript?.text ?? "nil", transcript?.segments ?? [])
        let result = try XCTUnwrap(transcript)
        XCTAssertTrue(result.text.lowercased().contains("tokyo"))
        XCTAssertTrue(result.text.lowercased().contains("passport"))
    }

    func testRecordingIsNamedAndSearchFindsTheMoment() async throws {
        let dir = try makeTempDir()
        let store = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir); try? FileManager.default.removeItem(at: store) }
        let file = dir.appendingPathComponent("New Recording 16.m4a")
        try say("Packing list for Tokyo. Passport, charger, and two jackets. Remember to book the airport train.", to: file)

        let items = await Planner.plan(root: dir, settings: SortSettings())
        let item = try XCTUnwrap(items.first)
        print("RECORDING →", item.newName, "|", item.folderPath)
        XCTAssertEqual(item.folderPath, "Recordings")
        XCTAssertFalse(item.newName.hasPrefix("New Recording"), item.newName)
        XCTAssertTrue(item.newName.hasSuffix("\(Namer.dateString(Date())).m4a"), item.newName)
        XCTAssertGreaterThan(item.newName.count, "2026-12-14.m4a".count + 3, item.newName)

        let index = await SearchIndex(storeURL: store.appendingPathComponent("i.json"))
        await index.update(root: dir)
        let hits = index.search("airport train")
        XCTAssertEqual(hits.first?.doc.name, "New Recording 16.m4a")
        XCTAssertNotNil(hits.first?.moment)
        print("MOMENT:", hits.first?.moment as Any)
        XCTAssertGreaterThan(hits.first?.moment ?? 0, 3)
    }

    func testVideoAudioTrackIsTranscribed() async throws {
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let audio = dir.appendingPathComponent("a.m4a")
        try say("The quarterly budget meeting is moved to Thursday.", to: audio)
        let movie = dir.appendingPathComponent("clip.mov")
        let session = try XCTUnwrap(AVAssetExportSession(asset: AVURLAsset(url: audio), presetName: AVAssetExportPresetPassthrough))
        try await session.export(to: movie, as: .mov)
        XCTAssertEqual(FileKind.detect(movie), .video)
        let transcript = await Transcriber.transcribe(movie, kind: .video)
        print("VIDEO TRANSCRIPT:", transcript?.text ?? "nil")
        XCTAssertTrue(transcript?.text.lowercased().contains("budget") == true)
    }
}

final class PhotoTests: XCTestCase {
    func scene(_ colors: [NSColor], seed: Int) -> NSImage {
        let size = CGSize(width: 800, height: 600)
        let image = NSImage(size: size)
        image.lockFocus()
        NSColor.white.setFill()
        NSRect(origin: .zero, size: size).fill()
        for (i, color) in colors.enumerated() {
            color.setFill()
            let x = CGFloat((i * 137 + seed * 53) % 600), y = CGFloat((i * 89 + seed * 71) % 400)
            NSBezierPath(rect: NSRect(x: x, y: y, width: 140, height: 120)).fill()
            NSBezierPath(ovalIn: NSRect(x: 600 - x, y: y + 40, width: 110, height: 110)).fill()
        }
        image.unlockFocus()
        return image
    }

    func blurred(_ image: NSImage, radius: Double) -> NSImage {
        let ci = CIImage(data: image.tiffRepresentation!)!
        let out = ci.clampedToExtent().applyingGaussianBlur(sigma: radius).cropped(to: ci.extent)
        let rep = NSCIImageRep(ciImage: out)
        let result = NSImage(size: rep.size)
        result.addRepresentation(rep)
        return result
    }

    func testNearDuplicatesPickSharpest() throws {
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let palette: [NSColor] = [.red, .blue, .orange, .systemGreen, .purple, .black, .systemPink]
        let base = scene(palette, seed: 1)
        try writePNG(base, to: dir.appendingPathComponent("IMG_0001.png"))
        let shifted = NSImage(size: base.size)
        shifted.lockFocus()
        NSColor.white.setFill(); NSRect(origin: .zero, size: base.size).fill()
        base.draw(at: NSPoint(x: 8, y: 5), from: .zero, operation: .sourceOver, fraction: 1)
        shifted.unlockFocus()
        try writePNG(blurred(shifted, radius: 1), to: dir.appendingPathComponent("IMG_0002.png"))
        try writePNG(scene([.systemTeal, .brown, .yellow, .gray], seed: 9), to: dir.appendingPathComponent("IMG_0003.png"))

        let groups = BestShots.scan(root: dir)
        XCTAssertEqual(groups.count, 1)
        let group = try XCTUnwrap(groups.first)
        print("BEST:", group.best.lastPathComponent, group.scores.mapValues { String(format: "%.2f", $0) })
        XCTAssertEqual(group.best.lastPathComponent, "IMG_0001.png")
        XCTAssertEqual(group.others.map(\.lastPathComponent), ["IMG_0002.png"])

        let history = History(storeURL: dir.appendingPathComponent("../\(UUID().uuidString).json").standardizedFileURL)
        let outcome = BestShots.archiveOthers(groups, root: dir, history: history)
        XCTAssertEqual(outcome.moved, 1)
        XCTAssertTrue(FileManager.default.fileExists(atPath: dir.appendingPathComponent("IMG_0001.png").path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: dir.appendingPathComponent("Old files/Near-duplicates/IMG_0002.png").path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: dir.appendingPathComponent("IMG_0003.png").path))
    }
}

struct FakeOccasions: OccasionProvider {
    var events: [Occasion]
    func occasions(on day: Date) async -> [Occasion] { events }
}

func writeJPEG(to url: URL, taken: String) throws {
    let image = drawLines(["x"], size: CGSize(width: 200, height: 100))
    let cg = image.cgImage(forProposedRect: nil, context: nil, hints: nil)!
    let dest = CGImageDestinationCreateWithURL(url as CFURL, "public.jpeg" as CFString, 1, nil)!
    CGImageDestinationAddImage(dest, cg, [kCGImagePropertyExifDictionary: [kCGImagePropertyExifDateTimeOriginal: taken]] as CFDictionary)
    CGImageDestinationFinalize(dest)
}

final class ImportTests: XCTestCase {
    func testCameraImportCopiesNamesAndIsIdempotent() throws {
        let volumes = try makeTempDir()
        let dest = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: volumes); try? FileManager.default.removeItem(at: dest) }
        let card = volumes.appendingPathComponent("EOS_DIGITAL")
        let dcim = card.appendingPathComponent("DCIM/100CANON")
        try FileManager.default.createDirectory(at: dcim, withIntermediateDirectories: true)
        try writeJPEG(to: dcim.appendingPathComponent("IMG_4100.JPG"), taken: "2026:11:08 14:32:10")
        try Data(count: 400).write(to: dcim.appendingPathComponent("MVI_0001.MOV"))
        try Data(count: 10).write(to: dcim.appendingPathComponent("notes.txt"))
        try FileManager.default.createDirectory(at: volumes.appendingPathComponent("Macintosh HD"), withIntermediateDirectories: true)

        XCTAssertEqual(CameraImport.cards(volumesRoot: volumes).map(\.lastPathComponent), ["EOS_DIGITAL"])
        XCTAssertEqual(CameraImport.media(on: card).count, 2)

        let first = CameraImport.importMedia(from: card, to: dest)
        XCTAssertEqual(first.copied, 2)
        XCTAssertTrue(FileManager.default.fileExists(atPath: dest.appendingPathComponent("Photos/2026/2026-11-08/2026-11-08 14.32.10 IMG_4100.JPG").path))
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: dest.appendingPathComponent("Videos").path), ["2026"])
        XCTAssertTrue(FileManager.default.fileExists(atPath: dcim.appendingPathComponent("IMG_4100.JPG").path))

        let again = CameraImport.importMedia(from: card, to: dest)
        XCTAssertEqual(again.copied, 0)
        XCTAssertEqual(again.skipped, 2)
    }

    func testOccasionNamesPhotoWithoutText() async throws {
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir); Occasions.provider = nil }
        let photo = dir.appendingPathComponent("IMG_7777.jpg")
        let blank = NSImage(size: CGSize(width: 400, height: 300))
        blank.lockFocus(); NSColor.systemBlue.setFill(); NSRect(x: 0, y: 0, width: 400, height: 300).fill(); blank.unlockFocus()
        let cg = blank.cgImage(forProposedRect: nil, context: nil, hints: nil)!
        let dest = CGImageDestinationCreateWithURL(photo as CFURL, "public.jpeg" as CFString, 1, nil)!
        CGImageDestinationAddImage(dest, cg, [kCGImagePropertyExifDictionary: [kCGImagePropertyExifDateTimeOriginal: "2026:11:08 14:32:10"]] as CFDictionary)
        CGImageDestinationFinalize(dest)

        Occasions.provider = FakeOccasions(events: [
            Occasion(title: "Dentist", start: Date(), allDay: false),
            Occasion(title: "Riya’s birthday", start: Date(), allDay: true),
        ])
        let items = await Planner.plan(root: dir, settings: SortSettings())
        let item = try XCTUnwrap(items.first)
        print("OCCASION →", item.newName, "|", item.folderPath)
        XCTAssertEqual(item.newName, "Riya’s birthday 2026-11-08.jpg")
        XCTAssertEqual(item.folderPath, "Photos")

        Occasions.provider = FakeOccasions(events: [Occasion(title: "Dentist", start: Date(), allDay: false)])
        let none = await Planner.plan(root: dir, settings: SortSettings())
        XCTAssertEqual(none.first?.newName, "Photo 2026-11-08.jpg")
    }

    func testOccasionPicking() {
        XCTAssertNil(Occasions.pick(from: [Occasion(title: "Standup", start: Date(), allDay: false)]))
        XCTAssertEqual(Occasions.pick(from: [Occasion(title: "Team dinner", start: Date(), allDay: false), Occasion(title: "Mum's birthday", start: Date(), allDay: true)]), "Mum's birthday")
    }

    func testExtraSourceSortsIntoMainLibrary() async throws {
        let main = try makeTempDir()
        let mail = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: main); try? FileManager.default.removeItem(at: mail) }
        try Data([4, 4, 4]).write(to: mail.appendingPathComponent("Setup.dmg"))
        let history = History(storeURL: main.appendingPathComponent("../\(UUID().uuidString).json").standardizedFileURL)
        let sorter = AutoSorter(root: mail, destination: main, settings: SortSettings(), history: history)
        sorter.settleSeconds = 0
        _ = await sorter.runOnce()
        XCTAssertTrue(FileManager.default.fileExists(atPath: main.appendingPathComponent("Installers/Setup.dmg").path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: mail.appendingPathComponent("Setup.dmg").path))
    }
}

final class CommandTests: XCTestCase {
    func middleOfLastMonth() -> Date {
        let cal = Calendar.current
        let start = cal.dateInterval(of: .month, for: cal.date(byAdding: .month, value: -1, to: Date())!)!.start
        return cal.date(byAdding: .day, value: 14, to: start)!
    }

    func setMTime(_ url: URL, _ date: Date) {
        let t = Int(date.timeIntervalSince1970)
        var times = [timeval(tv_sec: t, tv_usec: 0), timeval(tv_sec: t, tv_usec: 0)]
        utimes(url.path, &times)
    }

    func testParse() {
        XCTAssertEqual(Commands.parse("Move last month's receipts to Taxes")?.destination, "Taxes")
        XCTAssertEqual(Commands.parse("put all pdf invoices into the Work/Billing folder.")?.destination, "Work/Billing")
        XCTAssertEqual(Commands.parse("archive old screenshots")?.destination, "Old files/Archived")
        XCTAssertNil(Commands.parse("what did the trip cost"))
        XCTAssertFalse(Commands.looksLikeCommand("flight to Tokyo"))
    }

    func testBulkMovePreviewApplyAndUndo() async throws {
        let dir = try makeTempDir()
        let store = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir); try? FileManager.default.removeItem(at: store) }
        let last = middleOfLastMonth()
        let receipts = ["r1.pdf", "r2.pdf"].map { dir.appendingPathComponent($0) }
        for (i, url) in receipts.enumerated() {
            writeTextPDF(["Shop \(i)", "Receipt", "Thank you for your purchase", "Total $\(10 + i).00"], to: url)
            setMTime(url, last)
        }
        let thisMonth = dir.appendingPathComponent("r3.pdf")
        writeTextPDF(["Shop 3", "Receipt", "Thank you for your purchase", "Total $30.00"], to: thisMonth)
        let invoice = dir.appendingPathComponent("inv.pdf")
        writeTextPDF(["Nimbus", "Invoice", "Bill to: me", "Amount due $99.00"], to: invoice)
        setMTime(invoice, last)

        let index = SearchIndex(storeURL: store.appendingPathComponent("i.json"))
        await index.update(root: dir)

        let plan = try XCTUnwrap(Commands.plan("Move last month's receipts to Taxes", index: index, root: dir))
        XCTAssertEqual(Set(plan.moves.map { $0.from.lastPathComponent }), ["r1.pdf", "r2.pdf"])
        XCTAssertEqual(plan.destination, "Taxes")
        for url in receipts + [thisMonth, invoice] { XCTAssertTrue(FileManager.default.fileExists(atPath: url.path)) }
        XCTAssertFalse(FileManager.default.fileExists(atPath: dir.appendingPathComponent("Taxes").path))

        let history = History(storeURL: store.appendingPathComponent("h.json"))
        let outcome = Commands.apply(plan, history: history)
        XCTAssertEqual(outcome.moved, 2)
        XCTAssertTrue(FileManager.default.fileExists(atPath: dir.appendingPathComponent("Taxes/r1.pdf").path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: thisMonth.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: invoice.path))

        XCTAssertEqual(Mover.undoBatch(outcome.batchID, history: history), 2)
        for url in receipts { XCTAssertTrue(FileManager.default.fileExists(atPath: url.path)) }
        XCTAssertFalse(FileManager.default.fileExists(atPath: dir.appendingPathComponent("Taxes").path))
    }

    func testRefusesTooBroadAndDeselectedAreSkipped() async throws {
        let dir = try makeTempDir()
        let store = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir); try? FileManager.default.removeItem(at: store) }
        try "alpha notes about gardening plans".write(to: dir.appendingPathComponent("garden.txt"), atomically: true, encoding: .utf8)
        try "beta notes about gardening tools".write(to: dir.appendingPathComponent("tools.txt"), atomically: true, encoding: .utf8)
        let index = SearchIndex(storeURL: store.appendingPathComponent("i.json"))
        await index.update(root: dir)

        XCTAssertNil(Commands.plan("move files to Stuff", index: index, root: dir))

        var plan = try XCTUnwrap(Commands.plan("move gardening notes to Hobbies", index: index, root: dir))
        XCTAssertEqual(plan.moves.count, 2)
        plan.moves[0].isSelected = false
        let kept = plan.moves[0].from
        let history = History(storeURL: store.appendingPathComponent("h.json"))
        XCTAssertEqual(Commands.apply(plan, history: history).moved, 1)
        XCTAssertTrue(FileManager.default.fileExists(atPath: kept.path))

        let none = try XCTUnwrap(Commands.plan("move quantum chromodynamics to Physics", index: index, root: dir))
        XCTAssertTrue(none.moves.isEmpty)
    }

    func testStrictSearchIsNotFuzzy() async throws {
        let dir = try makeTempDir()
        let store = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir); try? FileManager.default.removeItem(at: store) }
        writeTextPDF(["ANA boarding pass", "Flight NH 211 to Tokyo"], to: dir.appendingPathComponent("Boarding pass.pdf"))
        let index = SearchIndex(storeURL: store.appendingPathComponent("i.json"))
        await index.update(root: dir)
        XCTAssertFalse(index.search("airplane", strict: false).isEmpty)
        XCTAssertTrue(index.search("airplane", strict: true).isEmpty)
        XCTAssertEqual(index.search("tokyo", strict: true).count, 1)
        XCTAssertEqual(index.search("boarding passes", strict: true).count, 1)
    }
}

final class SummaryTests: XCTestCase {
    func testSummaryHasThreePointsAndFallbackWorks() async throws {
        let text = "Nimbus Cloud Services raised the price of the Pro plan from $12 to $15 per month starting 1 January. Existing customers keep the old price until March. The company also added a free tier with 5 GB of storage. Support hours are unchanged and remain weekdays from 9 to 5."
        let summary = await Summarizer.summarize(text)
        print("SUMMARY:", summary.usedIntelligence, summary.title, summary.points)
        XCTAssertFalse(summary.points.isEmpty)
        XCTAssertLessThanOrEqual(summary.points.count, 3)
        let fallback = Summarizer.extractive(text, title: "T")
        XCTAssertEqual(fallback.points.count, 3)
        XCTAssertTrue(fallback.points[0].contains("Pro plan"))
    }

    func testTranslate() async throws {
        try XCTSkipUnless(Namer.intelligenceAvailable)
        let out = await Summarizer.translate("The invoice of $138.80 is due on 2026-10-02.", to: "Spanish")
        print("TRANSLATION:", out?.text ?? "nil", out?.figuresKept as Any)
        let result = try XCTUnwrap(out)
        XCTAssertNotEqual(result.text, "The invoice of $138.80 is due on 2026-10-02.")
        XCTAssertEqual(result.figuresKept, result.text.contains("138.80"))
    }
}

final class FiscalTests: XCTestCase {
    func date(_ y: Int, _ m: Int, _ d: Int) -> Date { Calendar.current.date(from: DateComponents(year: y, month: m, day: d))! }

    func testLabels() {
        XCTAssertEqual(FiscalYear.label(for: date(2026, 2, 10), startMonth: 4), "FY 2025-26")
        XCTAssertEqual(FiscalYear.label(for: date(2026, 4, 1), startMonth: 4), "FY 2026-27")
        XCTAssertEqual(FiscalYear.label(for: date(2026, 3, 31), startMonth: 4), "FY 2025-26")
        XCTAssertEqual(FiscalYear.label(for: date(2026, 2, 10), startMonth: 1), "2026")
        XCTAssertEqual(FiscalYear.label(for: date(2026, 1, 3), startMonth: 7), "FY 2025-26")
    }

    func testParseRange() throws {
        let fy = try XCTUnwrap(FiscalYear.parse("receipts for FY 2025-26", startMonth: 4))
        XCTAssertTrue(fy.range.contains(date(2025, 4, 1)))
        XCTAssertTrue(fy.range.contains(date(2026, 3, 31)))
        XCTAssertFalse(fy.range.contains(date(2026, 4, 1)))
        XCTAssertEqual(fy.label, "FY 2025-26")
        let cal = try XCTUnwrap(FiscalYear.parse("tax year 2025", startMonth: 1))
        XCTAssertTrue(cal.range.contains(date(2025, 12, 31)))
        XCTAssertFalse(cal.range.contains(date(2026, 1, 1)))
        XCTAssertNil(FiscalYear.parse("last month", startMonth: 4))
    }

    func testOldSavedSettingsStillDecodeAndKeepRules() throws {
        var old = SortSettings()
        old.rules = [try XCTUnwrap(RuleParser.parse("Invoices go in Work"))]
        let full = try JSONEncoder().encode(old)
        var json = try XCTUnwrap(JSONSerialization.jsonObject(with: full) as? [String: Any])
        json.removeValue(forKey: "fiscalStartMonth")
        json.removeValue(forKey: "learned")
        let legacy = try JSONSerialization.data(withJSONObject: json)
        let decoded = try JSONDecoder().decode(SortSettings.self, from: legacy)
        XCTAssertEqual(decoded.rules.count, 1)
        XCTAssertEqual(decoded.fiscalStartMonth, 1)
        XCTAssertEqual(try JSONDecoder().decode(SortSettings.self, from: Data("{}".utf8)), SortSettings())
    }

    func testTaxPapersGoToFinancialYearFolder() async throws {
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        writeTextPDF(["Income Tax Department", "Form 16", "Assessment year 2026-27", "Income tax deducted $4,200.00", "Date: 2026-02-10"], to: dir.appendingPathComponent("form.pdf"))
        var settings = SortSettings()
        settings.fiscalStartMonth = 4
        let items = await Planner.plan(root: dir, settings: settings)
        XCTAssertEqual(items.first?.folderPath, "Tax/FY 2025-26")
        settings.fiscalStartMonth = 1
        let calendar = await Planner.plan(root: dir, settings: settings)
        XCTAssertEqual(calendar.first?.folderPath, "Tax/2026")
    }
}

final class DocumentDateTests: XCTestCase {
    func testClearlyNamedFileStillFiledByItsOwnDate() async throws {
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        writeTextPDF(["Nimbus Cloud Services", "Invoice", "Bill to: me", "Amount due $50.00", "Invoice date: 2023-05-09"], to: dir.appendingPathComponent("Nimbus Invoice May.pdf"))
        let items = await Planner.plan(root: dir, settings: SortSettings())
        XCTAssertEqual(items.first?.newName, "Nimbus Invoice May.pdf")
        XCTAssertEqual(items.first?.folderPath, "Finance/2023")
    }
}

final class CollectionTests: XCTestCase {
    func photo(_ url: URL, taken: String, color: NSColor = .systemTeal) throws {
        let img = NSImage(size: CGSize(width: 120, height: 80))
        img.lockFocus(); color.setFill(); NSRect(x: 0, y: 0, width: 120, height: 80).fill(); img.unlockFocus()
        let cg = img.cgImage(forProposedRect: nil, context: nil, hints: nil)!
        let dest = CGImageDestinationCreateWithURL(url as CFURL, "public.jpeg" as CFString, 1, nil)!
        CGImageDestinationAddImage(dest, cg, [kCGImagePropertyExifDictionary: [kCGImagePropertyExifDateTimeOriginal: taken]] as CFDictionary)
        CGImageDestinationFinalize(dest)
    }

    func testTripsGroupTicketsBookingsNotesAndPhotos() async throws {
        let dir = try makeTempDir(); let store = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir); try? FileManager.default.removeItem(at: store) }
        writeTextPDF(["ANA boarding pass", "Flight NH 211 from Los Angeles to Tokyo Haneda", "Seat 34A departure 2026-11-02"], to: dir.appendingPathComponent("a.pdf"))
        writeTextPDF(["Booking confirmation", "Park Hyatt Tokyo", "Check-in 2026-11-03 check-out 2026-11-09", "Confirmation number 88213"], to: dir.appendingPathComponent("b.pdf"))
        writeTextPDF(["ANA boarding pass", "Flight NH 212 from Tokyo Haneda to Los Angeles", "Seat 12C departure 2026-11-10"], to: dir.appendingPathComponent("c.pdf"))
        writeTextPDF(["Air France boarding pass", "Flight AF 65 from Los Angeles to Paris", "Seat 8A departure 2026-12-20"], to: dir.appendingPathComponent("d.pdf"))
        writeTextPDF(["Booking confirmation", "Hotel Lutetia Paris", "Check-in 2026-12-21 check-out 2026-12-26", "Confirmation number 4410"], to: dir.appendingPathComponent("e.pdf"))
        try "Tokyo ideas: Shibuya crossing, Tsukiji breakfast, teamLab".write(to: dir.appendingPathComponent("ideas.txt"), atomically: true, encoding: .utf8)
        writeTextPDF(["Pacific Gas and Electric", "Your electricity bill", "Amount due $88.10"], to: dir.appendingPathComponent("bill.pdf"))
        try photo(dir.appendingPathComponent("IMG_1.jpg"), taken: "2026:11:05 10:00:00")
        try photo(dir.appendingPathComponent("IMG_2.jpg"), taken: "2026:03:05 10:00:00", color: .orange)

        let index = SearchIndex(storeURL: store.appendingPathComponent("i.json"))
        await index.update(root: dir)
        let trips = Collections.trips(from: Array(index.docs.values))
        print("TRIPS:", trips.map { ($0.title, $0.docs.map { URL(fileURLWithPath: $0.path).lastPathComponent }.sorted()) })
        XCTAssertEqual(trips.count, 2)
        let tokyo = try XCTUnwrap(trips.first { $0.title.lowercased().contains("tokyo") })
        let names = Set(tokyo.docs.map { URL(fileURLWithPath: $0.path).lastPathComponent })
        XCTAssertEqual(names, ["a.pdf", "b.pdf", "c.pdf", "ideas.txt", "IMG_1.jpg"])
        let paris = try XCTUnwrap(trips.first { $0.title.lowercased().contains("paris") })
        XCTAssertEqual(Set(paris.docs.map { URL(fileURLWithPath: $0.path).lastPathComponent }), ["d.pdf", "e.pdf"])
        XCTAssertEqual(paris.end.map(Namer.dateString), "2026-12-26")

        let plan = Collections.plan(tokyo, root: dir)
        XCTAssertEqual(plan.moves.count, 5)
        XCTAssertTrue(plan.destination.hasPrefix("Trips/"))
        let history = History(storeURL: store.appendingPathComponent("h.json"))
        let outcome = Commands.apply(plan, history: history)
        XCTAssertEqual(outcome.moved, 5)
        XCTAssertTrue(FileManager.default.fileExists(atPath: dir.appendingPathComponent("bill.pdf").path))
        XCTAssertEqual(Mover.undoBatch(outcome.batchID, history: history), 5)
        XCTAssertTrue(FileManager.default.fileExists(atPath: dir.appendingPathComponent("a.pdf").path))
    }

    func testStudiesClusterByTopic() async throws {
        let dir = try makeTempDir(); let store = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir); try? FileManager.default.removeItem(at: store) }
        let more = " The entropy of the surroundings must be tracked as well, because thermodynamic processes exchange heat and work. At constant temperature the entropy change equals heat divided by temperature, and thermodynamic equilibrium requires equal temperature everywhere."
        let thermo = [
            "Lecture one covers entropy and thermodynamic equilibrium. Entropy always increases in an isolated system, and thermodynamic equilibrium is reached when temperature gradients vanish. Temperature measures average kinetic energy." + more,
            "Problem set two: compute the entropy change for an ideal gas during isothermal expansion. Thermodynamic work depends on pressure and temperature. Entropy is a state function and temperature must be absolute." + more,
            "Summary notes: the second law of thermodynamics states that entropy of an isolated system never decreases. Equilibrium thermodynamic states maximise entropy at fixed temperature and volume." + more,
        ]
        for (i, t) in thermo.enumerated() { try t.write(to: dir.appendingPathComponent("lecture\(i).txt"), atomically: true, encoding: .utf8) }
        try "Grocery list for the weekend barbecue with friends: charcoal, sausages, buns, lemonade, napkins, and plenty of ice for the cooler because the weather forecast says it will be hot all weekend long in the afternoon.".write(to: dir.appendingPathComponent("list.txt"), atomically: true, encoding: .utf8)
        let index = SearchIndex(storeURL: store.appendingPathComponent("i.json"))
        await index.update(root: dir)
        let studies = Collections.studies(from: Array(index.docs.values))
        print("STUDIES:", studies.map { ($0.title, $0.docs.count) })
        XCTAssertEqual(studies.count, 1)
        XCTAssertEqual(studies[0].docs.count, 3)
        XCTAssertTrue(["Entropy", "Thermodynamic", "Temperature"].contains(studies[0].title), studies[0].title)
    }

    func testMemoriesGroupPhotosByDayWithOccasionTitle() async throws {
        let dir = try makeTempDir(); let store = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir); try? FileManager.default.removeItem(at: store); Occasions.provider = nil }
        for i in 0..<4 { try photo(dir.appendingPathComponent("IMG_\(i).jpg"), taken: "2026:11:08 1\(i):00:00", color: NSColor(calibratedHue: CGFloat(i) / 5, saturation: 1, brightness: 1, alpha: 1)) }
        try photo(dir.appendingPathComponent("IMG_9.jpg"), taken: "2026:11:09 10:00:00")
        let index = SearchIndex(storeURL: store.appendingPathComponent("i.json"))
        await index.update(root: dir)
        let base = Collections.memories(from: Array(index.docs.values))
        XCTAssertEqual(base.count, 1)
        XCTAssertEqual(base[0].docs.count, 4)
        Occasions.provider = FakeOccasions(events: [Occasion(title: "Riya’s birthday", start: Date(), allDay: true)])
        let titles = await Collections.memoryTitles(for: base)
        let titled = Collections.memories(from: Array(index.docs.values), titles: titles)
        XCTAssertEqual(titled[0].title, "Riya’s birthday")
        let plan = Collections.plan(titled[0], root: dir)
        XCTAssertEqual(plan.destination, "Memories/2026/2026-11-08 Riya’s birthday")
        XCTAssertEqual(plan.moves.count, 4)
    }

    func testReceiptBundleZipsCopiesOnly() async throws {
        let dir = try makeTempDir(); let store = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir); try? FileManager.default.removeItem(at: store) }
        let nov = ["2026-11-04", "2026-11-18"], oct = "2026-10-02"
        for (i, d) in (nov + [oct]).enumerated() {
            writeTextPDF(["Shop \(i)", "Receipt", "Thank you for your purchase", "Total $\(10 + i).00", "Date: \(d)"], to: dir.appendingPathComponent("r\(i).pdf"))
        }
        writeTextPDF(["Nimbus", "Invoice", "Bill to: me", "Amount due $99.00", "Invoice date: 2026-11-05"], to: dir.appendingPathComponent("inv.pdf"))
        let index = SearchIndex(storeURL: store.appendingPathComponent("i.json"))
        await index.update(root: dir)

        let cal = Calendar.current
        let now = cal.date(from: DateComponents(year: 2026, month: 11, day: 25))!
        let result = try XCTUnwrap(Bundles.run("bundle this month's receipts", index: index, root: dir, now: now))
        XCTAssertEqual(result.count, 2)
        XCTAssertTrue(result.url.path.hasSuffix(".zip"))
        let p = Process(); p.executableURL = URL(fileURLWithPath: "/usr/bin/unzip"); p.arguments = ["-l", result.url.path]
        let pipe = Pipe(); p.standardOutput = pipe; try p.run(); p.waitUntilExit()
        let listing = String(decoding: pipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        print("ZIP:", listing.split(separator: "\n").suffix(5).joined(separator: " | "))
        XCTAssertTrue(listing.contains("r0.pdf") && listing.contains("r1.pdf"))
        XCTAssertFalse(listing.contains("r2.pdf") || listing.contains("inv.pdf"))
        XCTAssertFalse(listing.contains("/._"), "zip should not contain AppleDouble files")
        XCTAssertEqual(listing.components(separatedBy: ".pdf").count - 1, 2, listing)
        for n in ["r0", "r1", "r2", "inv"] { XCTAssertTrue(FileManager.default.fileExists(atPath: dir.appendingPathComponent("\(n).pdf").path)) }

        XCTAssertNil(Bundles.run("bundle this month's holiday photos", index: index, root: dir, now: now))
        let both = try XCTUnwrap(Bundles.run("zip receipts and invoices for this month", index: index, root: dir, now: now))
        XCTAssertEqual(both.count, 3)
        let fy = try XCTUnwrap(Bundles.run("bundle receipts for FY 2026-27", index: index, root: dir, fiscalStartMonth: 4, now: now))
        XCTAssertEqual(fy.count, 3)
        XCTAssertTrue(fy.url.lastPathComponent.contains("FY 2026-27"), fy.url.lastPathComponent)
    }
}

final class OperationsTests: XCTestCase {
    func testSortFolderAndFindAreWhatShortcutsRun() async throws {
        let dir = try makeTempDir(); let store = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir); try? FileManager.default.removeItem(at: store) }
        writeTextPDF(["ANA boarding pass", "Flight NH 211 from Los Angeles to Tokyo Haneda", "Seat 34A departure 2026-11-02"], to: dir.appendingPathComponent("download (3).pdf"))
        try Data([5, 5]).write(to: dir.appendingPathComponent("Tool.dmg"))
        let history = History(storeURL: store.appendingPathComponent("h.json"))
        let outcome = await Operations.sortFolder(dir, settings: SortSettings(), history: history)
        XCTAssertEqual(outcome.moved, 2)

        let index = SearchIndex(storeURL: store.appendingPathComponent("i.json"))
        await index.update(root: dir)
        let found = Operations.find("flight to Tokyo", index: index)
        XCTAssertEqual(found.count, 1)
        XCTAssertTrue(found[0].path.contains("Travel"))
        XCTAssertTrue(Operations.find("quantum chromodynamics", index: index).isEmpty)

        try FileManager.default.removeItem(at: found[0])
        XCTAssertTrue(Operations.find("flight to Tokyo", index: index).isEmpty)
    }

    func testLoadSettingsDefaultsAndReadsSaved() throws {
        let suite = UserDefaults(suiteName: "petal-test-\(UUID().uuidString)")!
        XCTAssertEqual(Operations.loadSettings(defaults: suite), SortSettings())
        var s = SortSettings(); s.fiscalStartMonth = 4
        suite.set(try JSONEncoder().encode(s), forKey: "settings")
        XCTAssertEqual(Operations.loadSettings(defaults: suite).fiscalStartMonth, 4)
    }
}

final class PolishTests: XCTestCase {
    func date(_ y: Int, _ m: Int, _ d: Int, _ h: Int = 12) -> Date { Calendar.current.date(from: DateComponents(year: y, month: m, day: d, hour: h))! }

    func testSeasonsAndHemispheres() {
        XCTAssertEqual(Season.current(date(2026, 4, 10)), .spring)
        XCTAssertEqual(Season.current(date(2026, 7, 1)), .summer)
        XCTAssertEqual(Season.current(date(2026, 10, 31)), .autumn)
        XCTAssertEqual(Season.current(date(2026, 12, 14)), .winter)
        XCTAssertEqual(Season.current(date(2026, 1, 2)), .winter)
        XCTAssertEqual(Season.current(date(2026, 12, 14), southernHemisphere: true), .summer)
        XCTAssertEqual(Season.current(date(2026, 4, 10), southernHemisphere: true), .autumn)
    }

    func testChimeIsAudibleSoftAndClickFree() throws {
        let s = Chime.samples()
        XCTAssertEqual(s.count, Int(0.42 * 44_100))
        let peak = s.map(abs).max() ?? 0
        XCTAssertGreaterThan(peak, 0.2)
        XCTAssertLessThan(peak, 0.95)
        XCTAssertLessThan(abs(s.last ?? 1), 0.001)
        XCTAssertLessThan(abs(s.first ?? 1), 0.01)
        let rms = (s.map { $0 * $0 }.reduce(0, +) / Float(s.count)).squareRoot()
        XCTAssertGreaterThan(rms, 0.02)

        let wav = Chime.wav()
        XCTAssertEqual(String(decoding: wav.prefix(4), as: UTF8.self), "RIFF")
        XCTAssertEqual(String(decoding: wav[8..<12], as: UTF8.self), "WAVE")
        XCTAssertEqual(wav.count, 44 + s.count * 2)
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let file = dir.appendingPathComponent("chime.wav")
        try wav.write(to: file)
        let audio = try AVAudioFile(forReading: file)
        XCTAssertEqual(Int(audio.length), s.count)
        XCTAssertEqual(audio.fileFormat.sampleRate, 44_100)
    }

    func testQuietPolicy() {
        var p = QuietPolicy()
        XCTAssertTrue(p.isQuiet(focused: true))
        XCTAssertFalse(p.isQuiet(focused: false))
        p.quietDuringFocus = false
        XCTAssertFalse(p.isQuiet(focused: true))
        p.quietHoursEnabled = true
        XCTAssertTrue(p.isQuiet(focused: false, at: date(2026, 5, 1, 23)))
        XCTAssertTrue(p.isQuiet(focused: false, at: date(2026, 5, 1, 3)))
        XCTAssertFalse(p.isQuiet(focused: false, at: date(2026, 5, 1, 12)))
        p.quietFromHour = 13; p.quietToHour = 15
        XCTAssertTrue(p.isQuiet(focused: false, at: date(2026, 5, 1, 14)))
        XCTAssertFalse(p.isQuiet(focused: false, at: date(2026, 5, 1, 16)))
    }
}

final class FocusGuardTests: XCTestCase {
    func testFocusCheckNeverCrashesWithoutUsageDescription() async {
        XCTAssertFalse(FocusMonitor.canAsk)
        await FocusMonitor.requestAccess()
        XCTAssertFalse(FocusMonitor.isFocused)
    }
}

final class StaleDetectionTests: XCTestCase {
    func testFileReadByTheAppIsStillStaleByItsModificationDate() throws {
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let shot = dir.appendingPathComponent("Screenshot 2026-08-01 at 10.00.00.png")
        try Data(count: 50).write(to: shot)
        let now = Int(Date().timeIntervalSince1970)
        let old = now - 135 * 86_400
        var times = [timeval(tv_sec: now, tv_usec: 0), timeval(tv_sec: old, tv_usec: 0)]
        utimes(shot.path, &times)
        var thresholds = CleanupThresholds()
        thresholds.applicationsDirs = []
        let items = Cleanup.scan(root: dir, thresholds: thresholds)
        XCTAssertEqual(items.first?.kind, .oldScreenshot)
    }

    func testIndexPrunesDeletedFilesWhenRootIsASymlink() async throws {
        let real = try makeTempDir(); let store = try makeTempDir()
        let link = FileManager.default.temporaryDirectory.appendingPathComponent("link-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: real); try? FileManager.default.removeItem(at: store); try? FileManager.default.removeItem(at: link) }
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: real)
        try "alpha notes about gardening plans and tools".write(to: real.appendingPathComponent("a.txt"), atomically: true, encoding: .utf8)
        try "beta notes about gardening tools and soil".write(to: real.appendingPathComponent("b.txt"), atomically: true, encoding: .utf8)
        let index = SearchIndex(storeURL: store.appendingPathComponent("i.json"))
        await index.update(root: link)
        XCTAssertEqual(index.docs.count, 2)
        try FileManager.default.removeItem(at: real.appendingPathComponent("b.txt"))
        await index.update(root: link)
        XCTAssertEqual(index.docs.count, 1)
    }
}
