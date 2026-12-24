import Accelerate
import Photos
import UIKit
import Vision

/// 用 iPhone 內建的 Vision 辨識，照片不會離開手機
enum Analyzer {
    static func analyze(_ asset: PHAsset) -> AnalysisRecord? {
        autoreleasepool {
            guard let image = localImage(for: asset), let cgImage = image.cgImage else { return nil }

            let classify = VNClassifyImageRequest()
            let faces = VNDetectFaceRectanglesRequest()
            let feature = VNGenerateImageFeaturePrintRequest()
            feature.revision = VNGenerateImageFeaturePrintRequestRevision2

            let orientation = cgOrientation(image.imageOrientation)
            let handler = VNImageRequestHandler(cgImage: cgImage, orientation: orientation, options: [:])
            do {
                try handler.perform([classify, faces, feature])
            } catch {
                return nil
            }

            var scores: [String: Float] = [:]
            for item in classify.results ?? [] {
                scores[item.identifier] = item.confidence
            }
            // 只算夠大的臉，避免把背景路人當成主角
            let hasFace = (faces.results ?? []).contains { $0.boundingBox.height > 0.08 }

            var vector = Data()
            if let print = feature.results?.first, print.elementType == .float {
                vector = print.data
            }
            return AnalysisRecord(
                content: contentKind(scores: scores, hasFace: hasFace),
                hash: differenceHash(cgImage),
                vector: vector
            )
        }
    }

    // MARK: 內容分類

    private static let labels: [(ContentKind, Float, [String])] = [
        (.document, 0.6, ["document", "receipt", "printed_page", "handwriting", "book", "map"]),
        (.food, 0.5, ["food", "drink", "dessert", "meal", "fruit", "vegetable"]),
        (.animal, 0.5, ["animal", "cat", "dog", "bird", "fish", "insect"]),
        (.people, 0.6, ["people", "adult", "child", "baby", "crowd"]),
        (.landscape, 0.5, ["mountain", "ocean", "beach", "water_body", "lake", "river", "waterfall",
                           "forest", "sunset_sunrise", "blue_sky", "flower", "plant", "tree", "land", "snow"]),
        (.building, 0.5, ["building", "cityscape", "skyscraper", "house", "bridge", "street", "road", "structure"])
    ]

    private static func contentKind(scores: [String: Float], hasFace: Bool) -> ContentKind {
        for (kind, threshold, names) in labels {
            if kind == .people && hasFace { return .people }
            let best = names.compactMap { scores[$0] }.max() ?? 0
            if best >= threshold { return kind }
        }
        return .other
    }

    // MARK: 讀取縮圖（只用手機上已有的，不下載 iCloud 原檔）

    private static func localImage(for asset: PHAsset) -> UIImage? {
        let options = PHImageRequestOptions()
        options.isSynchronous = true
        options.isNetworkAccessAllowed = false
        options.deliveryMode = .highQualityFormat
        options.resizeMode = .fast

        var result: UIImage?
        PHImageManager.default().requestImage(
            for: asset,
            targetSize: CGSize(width: 400, height: 400),
            contentMode: .aspectFit,
            options: options
        ) { image, _ in
            result = image
        }
        return result
    }

    private static func cgOrientation(_ value: UIImage.Orientation) -> CGImagePropertyOrientation {
        switch value {
        case .up: return .up
        case .down: return .down
        case .left: return .left
        case .right: return .right
        case .upMirrored: return .upMirrored
        case .downMirrored: return .downMirrored
        case .leftMirrored: return .leftMirrored
        case .rightMirrored: return .rightMirrored
        @unknown default: return .up
        }
    }

    /// 把照片縮成 9x8 灰階後比較左右亮度，重複的照片會得到同一個數字
    private static func differenceHash(_ image: CGImage) -> UInt64 {
        let width = 9
        let height = 8
        var pixels = [UInt8](repeating: 0, count: width * height)
        let drawn = pixels.withUnsafeMutableBytes { buffer -> Bool in
            guard let context = CGContext(
                data: buffer.baseAddress,
                width: width,
                height: height,
                bitsPerComponent: 8,
                bytesPerRow: width,
                space: CGColorSpaceCreateDeviceGray(),
                bitmapInfo: CGImageAlphaInfo.none.rawValue
            ) else { return false }
            context.interpolationQuality = .medium
            context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
        guard drawn else { return 0 }

        var hash: UInt64 = 0
        for y in 0..<height {
            for x in 0..<(width - 1) {
                hash <<= 1
                if pixels[y * width + x] > pixels[y * width + x + 1] { hash |= 1 }
            }
        }
        return hash
    }
}

/// 找出重複與相似的照片
enum SimilarFinder {
    struct Item {
        let id: String
        let date: Date
        let isScreenshot: Bool
        let hash: UInt64
        let vector: Data
    }

    static func groups(items: [Item], threshold: Float) -> [[String]] {
        let sorted = items.sorted { $0.date < $1.date }
        var parent = Array(sorted.indices)

        func root(_ index: Int) -> Int {
            var current = index
            while parent[current] != current {
                parent[current] = parent[parent[current]]
                current = parent[current]
            }
            return current
        }

        // 連拍：和前 5 張、3 分鐘內的照片比較
        for index in sorted.indices {
            for previous in max(0, index - 5)..<index {
                let a = sorted[previous]
                let b = sorted[index]
                guard b.date.timeIntervalSince(a.date) <= 180 else { continue }
                // 截圖的版面本來就很像，所以用較嚴格的標準
                let limit = (a.isScreenshot || b.isScreenshot) ? min(threshold, 0.2) : threshold
                if distance(a.vector, b.vector) <= limit {
                    parent[root(index)] = root(previous)
                }
            }
        }

        // 重複存檔：不管時間隔多久，畫面指紋相同就再仔細比對
        var firstSeen: [UInt64: Int] = [:]
        for index in sorted.indices {
            let hash = sorted[index].hash
            guard hash.nonzeroBitCount >= 4 else { continue }
            if let first = firstSeen[hash] {
                if distance(sorted[first].vector, sorted[index].vector) <= 0.2 {
                    parent[root(index)] = root(first)
                }
            } else {
                firstSeen[hash] = index
            }
        }

        var members: [Int: [String]] = [:]
        var order: [Int] = []
        for index in sorted.indices {
            let key = root(index)
            if members[key] == nil { order.append(key) }
            members[key, default: []].append(sorted[index].id)
        }
        // 最新的一組排最前面
        return order.reversed().compactMap { key in
            guard let ids = members[key], ids.count > 1 else { return nil }
            return ids
        }
    }

    static func distance(_ a: Data, _ b: Data) -> Float {
        guard !a.isEmpty, a.count == b.count else { return .greatestFiniteMagnitude }
        let x = floats(a)
        let y = floats(b)
        var squared: Float = 0
        vDSP_distancesq(x, 1, y, 1, &squared, vDSP_Length(x.count))
        return squared.squareRoot()
    }

    private static func floats(_ data: Data) -> [Float] {
        var values = [Float](repeating: 0, count: data.count / MemoryLayout<Float>.stride)
        _ = values.withUnsafeMutableBytes { data.copyBytes(to: $0) }
        return values
    }
}
