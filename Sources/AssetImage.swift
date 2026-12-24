import AVKit
import Photos
import SwiftUI

@MainActor
final class ImageLoader: ObservableObject {
    @Published var image: UIImage?
    private var requestID: PHImageRequestID?

    func load(_ asset: PHAsset, size: CGSize, fill: Bool) {
        guard requestID == nil else { return }
        let options = PHImageRequestOptions()
        options.deliveryMode = .opportunistic
        options.isNetworkAccessAllowed = true
        requestID = PHImageManager.default().requestImage(
            for: asset,
            targetSize: size,
            contentMode: fill ? .aspectFill : .aspectFit,
            options: options
        ) { [weak self] image, _ in
            guard let image else { return }
            DispatchQueue.main.async { self?.image = image }
        }
    }

    func cancel() {
        if let requestID { PHImageManager.default().cancelImageRequest(requestID) }
        requestID = nil
    }
}

struct AssetImage: View {
    let asset: PHAsset
    let size: CGSize
    var fill = false
    @StateObject private var loader = ImageLoader()

    var body: some View {
        ZStack {
            if let image = loader.image {
                Image(uiImage: image)
                    .resizable()
                    .aspectRatio(contentMode: fill ? .fill : .fit)
            } else {
                ProgressView()
            }
        }
        .onAppear { loader.load(asset, size: size, fill: fill) }
        .onDisappear { loader.cancel() }
    }
}

/// 正方形縮圖
struct Thumbnail: View {
    let asset: PHAsset

    var body: some View {
        Color(.secondarySystemBackground)
            .aspectRatio(1, contentMode: .fit)
            .overlay {
                AssetImage(asset: asset, size: CGSize(width: 300, height: 300), fill: true)
            }
            .overlay(alignment: .bottomLeading) {
                if asset.mediaType == .video {
                    Image(systemName: "video.fill")
                        .font(.caption2)
                        .foregroundStyle(.white)
                        .shadow(radius: 2)
                        .padding(5)
                }
            }
            .clipped()
            .contentShape(Rectangle())
    }
}

struct PlayingVideo: Identifiable {
    let id: String
    let asset: PHAsset
}

struct VideoSheet: View {
    let asset: PHAsset
    @State private var player: AVPlayer?
    @State private var failed = false

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            if let player {
                VideoPlayer(player: player).ignoresSafeArea()
            } else if failed {
                Text("無法載入這部影片").foregroundStyle(.white)
            } else {
                ProgressView().tint(.white)
            }
        }
        .onAppear(perform: load)
        .onDisappear { player?.pause() }
    }

    private func load() {
        guard player == nil else { return }
        let options = PHVideoRequestOptions()
        options.isNetworkAccessAllowed = true
        PHImageManager.default().requestPlayerItem(forVideo: asset, options: options) { item, _ in
            DispatchQueue.main.async {
                guard let item else {
                    failed = true
                    return
                }
                let newPlayer = AVPlayer(playerItem: item)
                player = newPlayer
                newPlayer.play()
            }
        }
    }
}
