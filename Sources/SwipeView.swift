import Photos
import SwiftUI

struct SwipeView: View {
    let session: SwipeSession
    @EnvironmentObject private var store: LibraryStore
    @Environment(\.dismiss) private var dismiss
    @State private var video: PlayingVideo?

    private var remaining: [PHAsset] {
        session.ids.compactMap { id in
            store.isDecided(id) ? nil : store.assetByID[id]
        }
    }

    var body: some View {
        let queue = remaining
        NavigationStack {
            Group {
                if let current = queue.first {
                    VStack(spacing: 12) {
                        if session.album == .similar { groupStrip(current) }
                        cards(Array(queue.prefix(2)))
                        Text(caption(current))
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                        controls(current)
                    }
                    .padding(.bottom, 8)
                } else {
                    finished
                }
            }
            .navigationTitle(queue.isEmpty ? session.album.title : "\(session.album.title)・剩 \(queue.count)")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("關閉") { dismiss() }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("復原", systemImage: "arrow.uturn.backward") { store.undo() }
                        .disabled(!store.canUndo)
                }
            }
        }
        .sheet(item: $video) { VideoSheet(asset: $0.asset) }
    }

    // 下一張先疊在底下載好，滑起來才不會閃
    private func cards(_ visible: [PHAsset]) -> some View {
        ZStack {
            ForEach(Array(visible.reversed()), id: \.localIdentifier) { asset in
                SwipeCard(
                    asset: asset,
                    isTop: asset.localIdentifier == visible.first?.localIdentifier,
                    onPlay: { video = PlayingVideo(id: asset.localIdentifier, asset: asset) },
                    onDecision: { keep in store.decide([asset.localIdentifier], keep: keep) }
                )
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(.horizontal)
    }

    private func controls(_ asset: PHAsset) -> some View {
        HStack(spacing: 16) {
            Button {
                store.decide([asset.localIdentifier], keep: false)
            } label: {
                Label("刪除", systemImage: "arrow.left")
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 6)
            }
            .tint(.red)

            Button {
                store.decide([asset.localIdentifier], keep: true)
            } label: {
                Label("保留", systemImage: "arrow.right")
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 6)
            }
            .tint(.green)
        }
        .buttonStyle(.bordered)
        .padding(.horizontal)
    }

    private func groupStrip(_ current: PHAsset) -> some View {
        let id = current.localIdentifier
        let group = store.similarGroup(of: id)
        return VStack(spacing: 8) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(group, id: \.self) { member in
                        if let asset = store.assetByID[member] {
                            Thumbnail(asset: asset)
                                .frame(width: 56, height: 56)
                                .clipShape(RoundedRectangle(cornerRadius: 6))
                                .opacity(store.isInTrash(member) ? 0.3 : 1)
                                .overlay {
                                    RoundedRectangle(cornerRadius: 6)
                                        .stroke(member == id ? Color.accentColor : .clear, lineWidth: 3)
                                }
                        }
                    }
                }
                .padding(.horizontal)
                .padding(.vertical, 2)
            }
            if group.contains(where: { $0 != id && !store.isDecided($0) }) {
                Button("只保留這張，同組其他放進待刪區") { store.keepOnly(id) }
                    .font(.footnote)
            }
        }
    }

    private var finished: some View {
        ContentUnavailableView {
            Label("這一類整理完了", systemImage: "checkmark.circle")
        } description: {
            Text("待刪區目前有 \(store.trashAssets.count) 張，照片都還沒刪除。")
        } actions: {
            if !store.trashAssets.isEmpty {
                NavigationLink("檢查待刪區") { TrashReviewView() }
                    .buttonStyle(.borderedProminent)
            }
        }
    }

    private func caption(_ asset: PHAsset) -> String {
        guard let date = asset.creationDate else { return "沒有日期" }
        return date.formatted(date: .long, time: .shortened)
    }
}

struct SwipeCard: View {
    let asset: PHAsset
    let isTop: Bool
    let onPlay: () -> Void
    let onDecision: (Bool) -> Void

    @State private var offset: CGFloat = 0
    @State private var isLeaving = false
    private let threshold: CGFloat = 110

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 16)
                .fill(Color(.secondarySystemBackground))
            AssetImage(asset: asset, size: CGSize(width: 1400, height: 1400))
            if asset.mediaType == .video {
                Button(action: onPlay) {
                    Image(systemName: "play.circle.fill")
                        .font(.system(size: 64))
                        .foregroundStyle(.white)
                        .shadow(radius: 6)
                }
                .accessibilityLabel("播放影片")
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 16))
        .overlay(alignment: offset < 0 ? .topTrailing : .topLeading) { stamp }
        .offset(x: offset)
        .rotationEffect(.degrees(Double(offset) / 25))
        .contentShape(Rectangle())
        .gesture(drag)
        .allowsHitTesting(isTop && !isLeaving)
        .accessibilityHidden(!isTop)
        .sensoryFeedback(.impact, trigger: abs(offset) > threshold)
    }

    private var stamp: some View {
        Text(offset < 0 ? "刪除" : "保留")
            .font(.title.bold())
            .foregroundStyle(.white)
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
            .background(offset < 0 ? Color.red : Color.green, in: RoundedRectangle(cornerRadius: 10))
            .padding(20)
            .opacity(min(1, Double(abs(offset) / threshold)))
    }

    private var drag: some Gesture {
        DragGesture(minimumDistance: 10)
            .onChanged { value in
                offset = value.translation.width
            }
            .onEnded { value in
                let distance = value.translation.width
                let predicted = value.predictedEndTranslation.width
                // 要滑得夠遠，或朝同方向快速甩出，才算決定
                let flicked = abs(predicted) > 300 && abs(distance) > 40 && predicted * distance > 0
                guard abs(distance) > threshold || flicked else {
                    withAnimation(.spring) { offset = 0 }
                    return
                }
                let keep = distance > 0
                isLeaving = true
                withAnimation(.easeOut(duration: 0.2)) { offset = keep ? 700 : -700 }
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { onDecision(keep) }
            }
    }
}
