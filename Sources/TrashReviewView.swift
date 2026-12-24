import Photos
import SwiftUI

/// 一次看完所有左滑的照片，再確認後才真正刪除
struct TrashReviewView: View {
    @EnvironmentObject private var store: LibraryStore
    @State private var preview: PlayingVideo?
    @State private var confirming = false
    @State private var isDeleting = false
    @State private var message: String?

    private let columns = Array(repeating: GridItem(.flexible(), spacing: 2), count: 3)

    var body: some View {
        let items = store.trashAssets
        ScrollView {
            LazyVGrid(columns: columns, spacing: 2) {
                ForEach(items, id: \.localIdentifier) { asset in
                    cell(asset)
                }
            }
        }
        .overlay {
            if items.isEmpty {
                ContentUnavailableView("待刪區是空的", systemImage: "trash")
            }
        }
        .navigationTitle("待刪區（\(items.count)）")
        .navigationBarTitleDisplayMode(.inline)
        .safeAreaInset(edge: .bottom) {
            if !items.isEmpty { deleteBar(items.count) }
        }
        .alert("刪除這 \(items.count) 張？", isPresented: $confirming) {
            Button("取消", role: .cancel) {}
            Button("全部刪除", role: .destructive) { runDelete() }
        } message: {
            Text("如果有開 iCloud 照片，其他裝置上的也會一起刪除。")
        }
        .alert("結果", isPresented: Binding(get: { message != nil }, set: { if !$0 { message = nil } })) {
            Button("好") {}
        } message: {
            Text(message ?? "")
        }
        .sheet(item: $preview) { item in
            PreviewSheet(asset: item.asset)
                .environmentObject(store)
        }
    }

    private func cell(_ asset: PHAsset) -> some View {
        Thumbnail(asset: asset)
            .onTapGesture { preview = PlayingVideo(id: asset.localIdentifier, asset: asset) }
            .overlay(alignment: .topTrailing) {
                Button {
                    withAnimation { store.rescue(asset.localIdentifier) }
                } label: {
                    Image(systemName: "arrow.uturn.backward.circle.fill")
                        .font(.title2)
                        .symbolRenderingMode(.palette)
                        .foregroundStyle(.white, .black.opacity(0.6))
                        .frame(width: 44, height: 44)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("改成保留")
            }
            .disabled(isDeleting)
    }

    private func deleteBar(_ count: Int) -> some View {
        VStack(spacing: 8) {
            Text("點照片可放大，點 ↩ 改成保留")
                .font(.footnote)
                .foregroundStyle(.secondary)
            Button(role: .destructive) {
                confirming = true
            } label: {
                Text(isDeleting ? "刪除中…" : "全部刪除（\(count) 張）")
                    .font(.headline)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)
            }
            .buttonStyle(.borderedProminent)
            .tint(.red)
            .disabled(isDeleting)
        }
        .padding()
        .background(.bar)
    }

    private func runDelete() {
        isDeleting = true
        Task {
            let result = await store.deleteTrash()
            isDeleting = false
            message = result
        }
    }
}

struct PreviewSheet: View {
    let asset: PHAsset
    @EnvironmentObject private var store: LibraryStore
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Group {
                if asset.mediaType == .video {
                    VideoSheet(asset: asset)
                } else {
                    AssetImage(asset: asset, size: CGSize(width: 1800, height: 1800))
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("關閉") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("改成保留") {
                        store.rescue(asset.localIdentifier)
                        dismiss()
                    }
                }
            }
        }
    }
}
