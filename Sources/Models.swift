import Foundation

/// 依類型
enum PhotoType: String, CaseIterable, Hashable {
    case screenshot, selfie, portrait, live, panorama, video, photo

    var title: String {
        switch self {
        case .screenshot: return "截圖"
        case .selfie: return "自拍"
        case .portrait: return "人像模式"
        case .live: return "原況照片"
        case .panorama: return "全景"
        case .video: return "影片"
        case .photo: return "一般照片"
        }
    }

    var icon: String {
        switch self {
        case .screenshot: return "camera.viewfinder"
        case .selfie: return "person.crop.square"
        case .portrait: return "person.fill.viewfinder"
        case .live: return "livephoto"
        case .panorama: return "pano"
        case .video: return "video"
        case .photo: return "photo"
        }
    }
}

/// 依內容
enum ContentKind: String, Codable, CaseIterable, Hashable {
    case people, food, animal, landscape, building, document, other

    var title: String {
        switch self {
        case .people: return "人物"
        case .food: return "食物"
        case .animal: return "動物"
        case .landscape: return "風景與植物"
        case .building: return "建築與街景"
        case .document: return "文件與收據"
        case .other: return "其他"
        }
    }

    var icon: String {
        switch self {
        case .people: return "person.2"
        case .food: return "fork.knife"
        case .animal: return "pawprint"
        case .landscape: return "mountain.2"
        case .building: return "building.2"
        case .document: return "doc.text"
        case .other: return "square.grid.2x2"
        }
    }
}

enum Album: Hashable {
    case all
    case similar
    case type(PhotoType)
    case content(ContentKind)

    var title: String {
        switch self {
        case .all: return "全部未整理"
        case .similar: return "重複與相似"
        case .type(let value): return value.title
        case .content(let value): return value.title
        }
    }

    var icon: String {
        switch self {
        case .all: return "photo.on.rectangle.angled"
        case .similar: return "square.on.square"
        case .type(let value): return value.icon
        case .content(let value): return value.icon
        }
    }
}

/// 相似照片的判斷標準；數字越小越嚴格。想微調就改 distance。
enum Sensitivity: String, CaseIterable, Identifiable {
    case strict, normal, loose

    var id: String { rawValue }

    var title: String {
        switch self {
        case .strict: return "嚴格（幾乎一樣）"
        case .normal: return "標準"
        case .loose: return "寬鬆（找出更多）"
        }
    }

    var distance: Float {
        switch self {
        case .strict: return 0.25
        case .normal: return 0.40
        case .loose: return 0.55
        }
    }
}

/// 一張照片的辨識結果，存在手機裡，下次開啟不必重算
struct AnalysisRecord: Codable {
    var content: ContentKind
    var hash: UInt64
    var vector: Data
}

/// 滑動的紀錄
struct Decisions: Codable {
    var trash: [String] = []
    var kept: Set<String> = []
}

struct SwipeSession: Identifiable {
    let id = UUID()
    let album: Album
    let ids: [String]
}
