import Foundation
import Vision
import ImageIO

public struct PhotoGroup: Identifiable {
    public var id = UUID()
    public var best: URL
    public var others: [URL]
    public var scores: [URL: Float]
}

public enum BestShots {
    static func featurePrint(_ url: URL) -> VNFeaturePrintObservation? {
        let request = VNGenerateImageFeaturePrintRequest()
        let handler = VNImageRequestHandler(url: url)
        guard (try? handler.perform([request])) != nil else { return nil }
        return request.results?.first
    }

    static func quality(_ url: URL) -> Float {
        var score: Float = 0
        let aesthetics = VNCalculateImageAestheticsScoresRequest()
        if (try? VNImageRequestHandler(url: url).perform([aesthetics])) != nil, let result = aesthetics.results?.first {
            score += result.overallScore
        }
        if let source = CGImageSourceCreateWithURL(url as CFURL, nil),
           let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
           let w = props[kCGImagePropertyPixelWidth] as? Double, let h = props[kCGImagePropertyPixelHeight] as? Double {
            score += Float(min(w * h / 12_000_000, 1)) * 0.5
        }
        score += sharpness(url) * 0.5
        return score
    }

    static func sharpness(_ url: URL) -> Float {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceThumbnailMaxPixelSize: 256] as CFDictionary),
              let data = image.dataProvider?.data as Data? else { return 0 }
        let bytesPerRow = image.bytesPerRow, bpp = max(image.bitsPerPixel / 8, 1)
        guard bytesPerRow > 0, image.width > 2, image.height > 2 else { return 0 }
        var total = 0.0
        var count = 0.0
        data.withUnsafeBytes { raw in
            let p = raw.bindMemory(to: UInt8.self)
            for y in 1..<(image.height - 1) {
                for x in 1..<(image.width - 1) {
                    let i = y * bytesPerRow + x * bpp
                    guard i + bytesPerRow + bpp < p.count else { continue }
                    let lap = 4 * Int(p[i]) - Int(p[i - bpp]) - Int(p[i + bpp]) - Int(p[i - bytesPerRow]) - Int(p[i + bytesPerRow])
                    total += Double(lap * lap)
                    count += 1
                }
            }
        }
        guard count > 0 else { return 0 }
        return Float(min((total / count).squareRoot() / 40, 1))
    }

    public static func groups(in urls: [URL], threshold: Float = 0.35) -> [PhotoGroup] {
        let prints: [(URL, VNFeaturePrintObservation)] = urls.compactMap { url in featurePrint(url).map { (url, $0) } }
        var assigned = Set<Int>()
        var groups: [PhotoGroup] = []
        for i in prints.indices where !assigned.contains(i) {
            var members = [i]
            for j in prints.indices where j > i && !assigned.contains(j) {
                var distance: Float = 0
                if (try? prints[i].1.computeDistance(&distance, to: prints[j].1)) != nil, distance < threshold { members.append(j) }
            }
            guard members.count > 1 else { continue }
            members.forEach { assigned.insert($0) }
            let scores = Dictionary(uniqueKeysWithValues: members.map { (prints[$0].0, quality(prints[$0].0)) })
            let ordered = members.map { prints[$0].0 }.sorted { scores[$0]! > scores[$1]! }
            groups.append(PhotoGroup(best: ordered[0], others: Array(ordered.dropFirst()), scores: scores))
        }
        return groups
    }

    public static func scan(root: URL) -> [PhotoGroup] {
        let photos = SearchIndex.files(in: root).filter { [.photo, .image].contains(FileKind.detect($0)) && !$0.path.contains("/\(Cleanup.archiveFolder)/") }
        return groups(in: photos)
    }

    @discardableResult
    public static func archiveOthers(_ groups: [PhotoGroup], root: URL, history: History) -> MoveOutcome {
        var items: [CleanupItem] = []
        for group in groups {
            for url in group.others {
                let size = Int64((try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0)
                items.append(CleanupItem(url: url, kind: .stale, size: size, lastUsed: Date(), reason: "A better shot of this moment is kept: \(group.best.lastPathComponent)."))
            }
        }
        return Cleanup.archive(items, root: root, history: history, folder: "Near-duplicates")
    }
}
