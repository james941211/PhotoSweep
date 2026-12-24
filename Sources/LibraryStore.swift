import Photos
import SwiftUI

@MainActor
final class LibraryStore: NSObject, ObservableObject {
    @Published private(set) var status = PHPhotoLibrary.authorizationStatus(for: .readWrite)
    @Published private(set) var isLoading = true
    @Published private(set) var assets: [PHAsset] = []
    @Published private(set) var decisions = Decisions()
    @Published private(set) var groups: [[String]] = []
    @Published private(set) var counts: [Album: Int] = [:]
    @Published private(set) var isAnalyzing = false
    @Published private(set) var analyzed = 0
    @Published private(set) var analysisTotal = 0
    @Published private(set) var skipped = 0
    @Published private(set) var canUndo = false
    @Published var sensitivity: Sensitivity {
        didSet {
            UserDefaults.standard.set(sensitivity.rawValue, forKey: "sensitivity")
            regroup()
        }
    }

    private(set) var assetByID: [String: PHAsset] = [:]
    private var types: [String: PhotoType] = [:]
    private var records: [String: AnalysisRecord] = [:]
    private var groupIndex: [String: Int] = [:]
    private var trashSet: Set<String> = []
    private var history: [[String]] = []
    private var started = false
    private var regroupVersion = 0

    override init() {
        let saved = UserDefaults.standard.string(forKey: "sensitivity") ?? ""
        sensitivity = Sensitivity(rawValue: saved) ?? .normal
        super.init()
    }

    // MARK: 啟動

    func start() async {
        if status == .notDetermined {
            status = await PHPhotoLibrary.requestAuthorization(for: .readWrite)
        }
        guard status == .authorized || status == .limited, !started else { return }
        started = true
        decisions = Storage.loadDecisions()
        trashSet = Set(decisions.trash)
        records = await Task.detached { Storage.loadRecords() }.value
        PHPhotoLibrary.shared().register(self)
        await reload()
    }

    func reload() async {
        let snapshot = await Task.detached(priority: .userInitiated) { PhotoLibraryService.load() }.value
        assets = snapshot.assets
        types = snapshot.types
        assetByID = Dictionary(snapshot.assets.map { ($0.localIdentifier, $0) }, uniquingKeysWith: { first, _ in first })
        isLoading = false
        recount()
        regroup()
        startAnalysis()
    }

    // MARK: 分類

    func isDecided(_ id: String) -> Bool {
        trashSet.contains(id) || decisions.kept.contains(id)
    }

    func pendingIDs(in album: Album) -> [String] {
        switch album {
        case .all:
            return assets.map(\.localIdentifier).filter { !isDecided($0) }
        case .type(let type):
            return assets.map(\.localIdentifier).filter { types[$0] == type && !isDecided($0) }
        case .content(let kind):
            return assets.map(\.localIdentifier).filter { records[$0]?.content == kind && !isDecided($0) }
        case .similar:
            var result: [String] = []
            for group in groups {
                // 同組只剩一張沒被丟掉時，就不用再挑了
                let remaining = group.filter { assetByID[$0] != nil && !trashSet.contains($0) }
                if remaining.count > 1 {
                    result += remaining.filter { !decisions.kept.contains($0) }
                }
            }
            return result
        }
    }

    func recount() {
        var result: [Album: Int] = [:]
        for asset in assets {
            let id = asset.localIdentifier
            if isDecided(id) { continue }
            result[.all, default: 0] += 1
            if let type = types[id] { result[.type(type), default: 0] += 1 }
            if let record = records[id] { result[.content(record.content), default: 0] += 1 }
        }
        result[.similar] = pendingIDs(in: .similar).count
        counts = result
    }

    /// 和這張照片同一組的所有照片（包含自己）
    func similarGroup(of id: String) -> [String] {
        guard let index = groupIndex[id], groups.indices.contains(index) else { return [] }
        return groups[index].filter { assetByID[$0] != nil }
    }

    func isInTrash(_ id: String) -> Bool { trashSet.contains(id) }

    private func regroup() {
        regroupVersion += 1
        let version = regroupVersion
        let threshold = sensitivity.distance
        let items: [SimilarFinder.Item] = assets.compactMap { asset in
            guard asset.mediaType == .image, let record = records[asset.localIdentifier] else { return nil }
            return SimilarFinder.Item(
                id: asset.localIdentifier,
                date: asset.creationDate ?? .distantPast,
                isScreenshot: asset.mediaSubtypes.contains(.photoScreenshot),
                hash: record.hash,
                vector: record.vector
            )
        }
        Task {
            let found = await Task.detached(priority: .utility) {
                SimilarFinder.groups(items: items, threshold: threshold)
            }.value
            guard version == regroupVersion else { return }
            groups = found
            groupIndex = [:]
            for (index, group) in found.enumerated() {
                for id in group { groupIndex[id] = index }
            }
            recount()
        }
    }

    // MARK: 辨識

    private func startAnalysis() {
        guard !isAnalyzing else { return }
        let todo = assets.filter { records[$0.localIdentifier] == nil }
        guard !todo.isEmpty else {
            skipped = 0
            return
        }
        isAnalyzing = true
        analyzed = 0
        skipped = 0
        analysisTotal = todo.count
        UIApplication.shared.isIdleTimerDisabled = true

        Task {
            var start = 0
            while start < todo.count {
                let end = min(start + 40, todo.count)
                let chunk = Array(todo[start..<end])
                let found = await Task.detached(priority: .utility) { () -> [String: AnalysisRecord] in
                    var result: [String: AnalysisRecord] = [:]
                    for asset in chunk {
                        if let record = Analyzer.analyze(asset) {
                            result[asset.localIdentifier] = record
                        }
                    }
                    return result
                }.value
                records.merge(found) { _, new in new }
                skipped += chunk.count - found.count
                analyzed = end
                start = end
                recount()
                if (end / 40) % 25 == 0 { Storage.save(records) }
            }
            isAnalyzing = false
            UIApplication.shared.isIdleTimerDisabled = false
            Storage.save(records)
            regroup()
        }
    }

    // MARK: 滑動

    func decide(_ ids: [String], keep: Bool) {
        let fresh = ids.filter { !isDecided($0) }
        guard !fresh.isEmpty else { return }
        apply(fresh, keep: keep)
        history.append(fresh)
        finishChange()
    }

    /// 相似照片：保留這張，同組其他還沒決定的全部放進待刪區
    func keepOnly(_ id: String) {
        guard !isDecided(id) else { return }
        let others = similarGroup(of: id).filter { $0 != id && !isDecided($0) }
        apply([id], keep: true)
        apply(others, keep: false)
        history.append([id] + others)
        finishChange()
    }

    func undo() {
        guard let last = history.popLast() else { return }
        let ids = Set(last)
        decisions.kept.subtract(ids)
        decisions.trash.removeAll { ids.contains($0) }
        trashSet.subtract(ids)
        finishChange()
    }

    /// 從待刪區救回
    func rescue(_ id: String) {
        decisions.trash.removeAll { $0 == id }
        trashSet.remove(id)
        decisions.kept.insert(id)
        finishChange()
    }

    func forgetKept() {
        decisions.kept = []
        history = []
        finishChange()
        recount()
    }

    private func apply(_ ids: [String], keep: Bool) {
        if keep {
            decisions.kept.formUnion(ids)
        } else {
            decisions.trash += ids
            trashSet.formUnion(ids)
        }
    }

    private func finishChange() {
        canUndo = !history.isEmpty
        Storage.save(decisions)
    }

    // MARK: 真正刪除

    var trashAssets: [PHAsset] {
        decisions.trash.compactMap { assetByID[$0] }
    }

    /// 回傳要顯示給使用者的訊息；使用者在系統視窗按取消時回傳 nil
    func deleteTrash() async -> String? {
        let all = trashAssets
        let targets = all.filter { $0.canPerform(.delete) }
        guard !targets.isEmpty else { return "這些照片不允許由 App 刪除。" }

        let (success, error): (Bool, Error?) = await withCheckedContinuation { continuation in
            PhotoLibraryService.delete(targets) { success, error in
                continuation.resume(returning: (success, error))
            }
        }
        guard success else {
            if let error = error as? PHPhotosError, error.code == .userCancelled { return nil }
            return "沒有刪除任何照片：\(error?.localizedDescription ?? "未知的錯誤")"
        }

        let removed = Set(targets.map(\.localIdentifier))
        decisions.trash.removeAll { removed.contains($0) }
        trashSet.subtract(removed)
        for id in removed { records[id] = nil }
        history = []
        finishChange()
        Storage.save(records)
        await reload()

        var message = "已刪除 \(targets.count) 張。照片會先留在「最近刪除」約 30 天；想立刻釋放空間，請到「照片」App 的「最近刪除」再清空一次。"
        if targets.count < all.count {
            message += "\n另外有 \(all.count - targets.count) 張不允許由 App 刪除。"
        }
        return message
    }
}

extension LibraryStore: PHPhotoLibraryChangeObserver {
    nonisolated func photoLibraryDidChange(_ changeInstance: PHChange) {
        Task { @MainActor in
            await self.reload()
        }
    }
}
