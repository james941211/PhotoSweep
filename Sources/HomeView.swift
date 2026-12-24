import Photos
import SwiftUI

@main
struct PhotoSweepApp: App {
    @StateObject private var store = LibraryStore()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(store)
                .task { await store.start() }
        }
    }
}

struct RootView: View {
    @EnvironmentObject private var store: LibraryStore

    var body: some View {
        switch store.status {
        case .denied, .restricted:
            ContentUnavailableView {
                Label("沒有照片權限", systemImage: "lock")
            } description: {
                Text("請到設定開啟「照片」的完整取用權限。")
            } actions: {
                Button("打開設定") {
                    if let url = URL(string: UIApplication.openSettingsURLString) {
                        UIApplication.shared.open(url)
                    }
                }
                .buttonStyle(.borderedProminent)
            }
        default:
            if store.isLoading {
                ProgressView("讀取相簿中")
            } else {
                HomeView()
            }
        }
    }
}

struct HomeView: View {
    @EnvironmentObject private var store: LibraryStore
    @State private var session: SwipeSession?
    @State private var confirmForget = false

    var body: some View {
        NavigationStack {
            List {
                if store.status == .limited {
                    Text("目前只能看到你選取的部分照片。想整理整本相簿，請到「設定」把照片權限改成完整取用。")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }

                Section {
                    row(.all)
                    row(.similar)
                }

                Section("類型") {
                    ForEach(PhotoType.allCases, id: \.self) { type in
                        if count(.type(type)) > 0 { row(.type(type)) }
                    }
                }

                Section {
                    ForEach(ContentKind.allCases, id: \.self) { kind in
                        if count(.content(kind)) > 0 { row(.content(kind)) }
                    }
                } header: {
                    Text("內容")
                } footer: {
                    analysisFooter
                }
            }
            .navigationTitle("相簿整理")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) { menu }
            }
            .safeAreaInset(edge: .bottom) { trashButton }
            .onAppear { store.recount() }
        }
        .fullScreenCover(item: $session, onDismiss: { store.recount() }) { session in
            SwipeView(session: session)
                .environmentObject(store)
        }
        .confirmationDialog("清除「已保留」的紀錄？", isPresented: $confirmForget, titleVisibility: .visible) {
            Button("清除並重新整理") { store.forgetKept() }
        } message: {
            Text("右滑保留過的照片會重新出現，照片本身不受影響。")
        }
    }

    private func count(_ album: Album) -> Int { store.counts[album] ?? 0 }

    private func row(_ album: Album) -> some View {
        Button {
            session = SwipeSession(album: album, ids: store.pendingIDs(in: album))
        } label: {
            HStack {
                Label(album.title, systemImage: album.icon)
                    .foregroundStyle(Color.primary)
                Spacer()
                Text("\(count(album))")
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }
            .contentShape(Rectangle())
        }
        .disabled(count(album) == 0)
    }

    @ViewBuilder
    private var analysisFooter: some View {
        if store.isAnalyzing {
            VStack(alignment: .leading, spacing: 6) {
                ProgressView(value: Double(store.analyzed), total: Double(max(store.analysisTotal, 1)))
                Text("辨識中 \(store.analyzed) / \(store.analysisTotal)，請讓 App 保持開啟。可以先開始滑。")
            }
        } else if store.skipped > 0 {
            Text("有 \(store.skipped) 張沒有可用的本機縮圖（通常只存在 iCloud），還沒辨識。")
        }
    }

    private var menu: some View {
        Menu {
            Picker("相似判斷標準", selection: $store.sensitivity) {
                ForEach(Sensitivity.allCases) { value in
                    Text(value.title).tag(value)
                }
            }
            .pickerStyle(.menu)
            Button("重新整理已保留的照片", systemImage: "arrow.counterclockwise") {
                confirmForget = true
            }
        } label: {
            Label("更多", systemImage: "ellipsis.circle")
        }
    }

    @ViewBuilder
    private var trashButton: some View {
        let total = store.trashAssets.count
        if total > 0 {
            NavigationLink {
                TrashReviewView()
            } label: {
                Label("檢查待刪區（\(total) 張）", systemImage: "trash")
                    .font(.headline)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)
            }
            .buttonStyle(.borderedProminent)
            .tint(.red)
            .padding()
        }
    }
}
