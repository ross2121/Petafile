import AppKit

let out = CommandLine.arguments[1]
let width: CGFloat = 1280

func render(_ name: String, size: NSSize, draw: (NSRect) -> Void) {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width), pixelsHigh: Int(size.height), bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    draw(NSRect(origin: .zero, size: size))
    NSGraphicsContext.restoreGraphicsState()
    try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: "\(out)/\(name).png"))
}

func text(_ s: String, size: CGFloat, weight: NSFont.Weight, color: NSColor, in rect: NSRect) {
    let style = NSMutableParagraphStyle()
    style.alignment = .center
    let attrs: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: size, weight: weight), .foregroundColor: color, .paragraphStyle: style]
    let str = NSAttributedString(string: s, attributes: attrs)
    let h = str.boundingRect(with: rect.size, options: [.usesLineFragmentOrigin]).height
    str.draw(with: NSRect(x: rect.minX, y: rect.midY - h / 2, width: rect.width, height: h), options: [.usesLineFragmentOrigin])
}

let bg = NSColor(calibratedRed: 0.09, green: 0.09, blue: 0.1, alpha: 1)
let accent = NSColor(calibratedRed: 0.98, green: 0.62, blue: 0.75, alpha: 1)

let captions = [
    "Point Petalfile at a messy folder. It reads every file on your Mac.",
    "One click: files renamed by what is inside and filed into folders.",
    "Everything sorted: Finance, Travel, Tax, Contracts, Documents.",
    "Search by meaning: \"flight to Tokyo\" finds the boarding pass and hotel.",
    "Clean Up moves old files aside. Nothing is ever deleted.",
    "Collections spot trips and receipts on their own.",
    "Write rules in plain English.",
    "Every move is in History, and every move can be undone.",
    "Press ⌘K and just say what you want done.",
]
for (i, c) in captions.enumerated() {
    render("cap\(i)", size: NSSize(width: width, height: 120)) { r in
        bg.setFill(); r.fill()
        accent.setFill(); NSRect(x: 0, y: r.height - 4, width: r.width, height: 4).fill()
        text(c, size: 34, weight: .semibold, color: .white, in: r.insetBy(dx: 40, dy: 10))
    }
}

let full = NSSize(width: width, height: CGFloat(Int(CommandLine.arguments[2])!))
render("title", size: full) { r in
    bg.setFill(); r.fill()
    text("🌸", size: 120, weight: .regular, color: .white, in: NSRect(x: 0, y: r.midY + 60, width: r.width, height: 180))
    text("Petalfile", size: 96, weight: .bold, color: .white, in: NSRect(x: 0, y: r.midY - 60, width: r.width, height: 130))
    text("Your files, sorted by what is inside them. Private, on-device.", size: 34, weight: .regular, color: accent, in: NSRect(x: 0, y: r.midY - 160, width: r.width, height: 80))
}
func listing(_ name: String, heading: String, sub: String, lines: [String]) {
    render(name, size: full) { r in
        bg.setFill(); r.fill()
        text(heading, size: 54, weight: .bold, color: .white, in: NSRect(x: 0, y: r.height - 150, width: r.width, height: 90))
        text(sub, size: 28, weight: .regular, color: accent, in: NSRect(x: 0, y: r.height - 210, width: r.width, height: 50))
        let panel = NSRect(x: 140, y: 60, width: r.width - 280, height: r.height - 300)
        NSColor(white: 0.14, alpha: 1).setFill()
        NSBezierPath(roundedRect: panel, xRadius: 18, yRadius: 18).fill()
        let rowHeight = min(44, (panel.height - 40) / CGFloat(max(lines.count, 1)))
        for (i, line) in lines.enumerated() {
            let folder = line.hasSuffix("/")
            let indent: CGFloat = line.hasPrefix("  ") ? 48 : 0
            let label = (folder ? "📁  " : "📄  ") + line.trimmingCharacters(in: .whitespaces).trimmingCharacters(in: CharacterSet(charactersIn: "/"))
            let attrs: [NSAttributedString.Key: Any] = [
                .font: NSFont.systemFont(ofSize: rowHeight * 0.55, weight: folder ? .semibold : .regular),
                .foregroundColor: folder ? accent : NSColor(white: 0.92, alpha: 1),
            ]
            NSAttributedString(string: label, attributes: attrs).draw(at: NSPoint(x: panel.minX + 40 + indent, y: panel.maxY - 30 - rowHeight * CGFloat(i + 1)))
        }
    }
}

if CommandLine.arguments.count > 4 {
    let before = (try? String(contentsOfFile: CommandLine.arguments[3], encoding: .utf8))?.split(separator: "\n").map(String.init) ?? []
    let after = (try? String(contentsOfFile: CommandLine.arguments[4], encoding: .utf8))?.split(separator: "\n").map(String.init) ?? []
    listing("before", heading: "Before", sub: "A real folder on your Mac, the way downloads pile up", lines: before)
    listing("after", heading: "After", sub: "The same folder in Finder, sorted and renamed by Petalfile", lines: after)
}

render("end", size: full) { r in
    bg.setFill(); r.fill()
    text("Petalfile", size: 96, weight: .bold, color: .white, in: NSRect(x: 0, y: r.midY + 20, width: r.width, height: 130))
    text("Sort · Rename · Search · Clean up · Undo anything", size: 36, weight: .medium, color: accent, in: NSRect(x: 0, y: r.midY - 80, width: r.width, height: 80))
    text("Runs entirely on your Mac", size: 30, weight: .regular, color: NSColor(white: 0.7, alpha: 1), in: NSRect(x: 0, y: r.midY - 160, width: r.width, height: 60))
}
