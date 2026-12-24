import Foundation
import Photos

/// 滑動紀錄與辨識結果的存檔
enum Storage {
    private static let queue = DispatchQueue(label: "photosweep.storage", qos: .utility)

    private static func url(_ name: String) -> URL {
        let folder = URL.applicationSupportDirectory
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder.appendingPathComponent(name)
    }

    static func loadDecisions() -> Decisions {
        guard let data = try? Data(contentsOf: url("decisions.json")),
              let value = try? JSONDecoder().decode(Decisions.self, from: data) else { return Decisions() }
        return value
    }

    static func save(_ decisions: Decisions) {
        queue.async {
            guard let data = try? JSONEncoder().encode(decisions) else { return }
            try? data.write(to: url("decisions.json"), options: .atomic)
        }
    }

    static func loadRecords() -> [String: AnalysisRecord] {
        guard let data = try? Data(contentsOf: url("analysis.plist")),
              let value = try? PropertyListDecoder().decode([String: AnalysisRecord].self, from: data)
        else { return [:] }
        return value
    }

    static func save(_ records: [String: AnalysisRecord]) {
        queue.async {
            let encoder = PropertyListEncoder()
            encoder.outputFormat = .binary
            guard let data = try? encoder.encode(records) else { return }
            try? data.write(to: url("analysis.plist"), options: .atomic)
        }
    }
}

struct LibrarySnapshot {
    var assets: [PHAsset] = []
    var types: [String: PhotoType] = [:]
}

enum PhotoLibraryService {
    static func load() -> LibrarySnapshot {
        let options = PHFetchOptions()
        options.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: false)]
        options.includeAssetSourceTypes = .typeUserLibrary

        var selfies = Set<String>()
        PHAssetCollection.fetchAssetCollections(
            with: .smartAlbum, subtype: .smartAlbumSelfPortraits, options: nil
        ).enumerateObjects { collection, _, _ in
            PHAsset.fetchAssets(in: collection, options: nil).enumerateObjects { asset, _, _ in
                selfies.insert(asset.localIdentifier)
            }
        }

        var snapshot = LibrarySnapshot()
        PHAsset.fetchAssets(with: options).enumerateObjects { asset, _, _ in
            guard asset.mediaType == .image || asset.mediaType == .video else { return }
            snapshot.assets.append(asset)
            snapshot.types[asset.localIdentifier] = photoType(asset, selfies: selfies)
        }
        return snapshot
    }

    private static func photoType(_ asset: PHAsset, selfies: Set<String>) -> PhotoType {
        if asset.mediaType == .video { return .video }
        if asset.mediaSubtypes.contains(.photoScreenshot) { return .screenshot }
        if selfies.contains(asset.localIdentifier) { return .selfie }
        if asset.mediaSubtypes.contains(.photoDepthEffect) { return .portrait }
        if asset.mediaSubtypes.contains(.photoPanorama) { return .panorama }
        if asset.mediaSubtypes.contains(.photoLive) { return .live }
        return .photo
    }

    /// 唯一會刪除照片的地方。iOS 還會再跳出一次系統確認。
    static func delete(_ assets: [PHAsset], completion: @escaping (Bool, Error?) -> Void) {
        PHPhotoLibrary.shared().performChanges({
            PHAssetChangeRequest.deleteAssets(assets as NSArray)
        }, completionHandler: { success, error in
            DispatchQueue.main.async { completion(success, error) }
        })
    }
}
