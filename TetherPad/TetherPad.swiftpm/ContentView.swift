import SwiftUI

struct ContentView: View {
    @EnvironmentObject private var store: PhotoStore
    @Environment(\.horizontalSizeClass) private var sizeClass
    @State private var showGuide = false
    @State private var showFullResolution = false
    @State private var confirmDeleteAll = false

    var body: some View {
        VStack(spacing: 0) {
            StatusBar(showGuide: $showGuide, confirmDeleteAll: $confirmDeleteAll)
            Divider()
            if sizeClass == .regular {
                HStack(spacing: 0) {
                    viewer
                    Divider()
                    ScrollView {
                        InfoPanel(showFullResolution: $showFullResolution)
                    }
                    .frame(width: 300)
                    .background(Color(white: 0.09))
                }
            } else {
                viewer
                Divider()
                ScrollView {
                    InfoPanel(showFullResolution: $showFullResolution)
                }
                .frame(maxHeight: 260)
                .background(Color(white: 0.09))
            }
            Divider()
            Filmstrip()
                .frame(height: 112)
                .background(Color(white: 0.06))
        }
        .background(Color.black)
        .sheet(isPresented: $showGuide) { SetupGuide() }
        .fullScreenCover(isPresented: $showFullResolution) {
            if let photo = store.selectedPhoto {
                FullResolutionView(url: photo.url)
            }
        }
        .confirmationDialog("받은 사진을 모두 지울까요?", isPresented: $confirmDeleteAll, titleVisibility: .visible) {
            Button("모두 삭제", role: .destructive) { store.deleteAll() }
        } message: {
            Text("이 iPad에 저장된 사진만 지워집니다. 카메라 메모리 카드의 사진은 그대로입니다.")
        }
    }

    @ViewBuilder
    private var viewer: some View {
        if let photo = store.selectedPhoto {
            PhotoViewer(photo: photo)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            EmptyState(showGuide: $showGuide)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}

// MARK: - 상단 상태 표시줄

struct StatusBar: View {
    @EnvironmentObject private var store: PhotoStore
    @Binding var showGuide: Bool
    @Binding var confirmDeleteAll: Bool
    @State private var addresses: [NetworkAddress] = []

    var body: some View {
        HStack(spacing: 14) {
            HStack(spacing: 6) {
                Circle().fill(statusColor).frame(width: 10, height: 10)
                Text(statusText).font(.subheadline.weight(.semibold))
            }

            if addresses.isEmpty {
                Text("네트워크 연결 없음").font(.caption).foregroundStyle(.secondary)
            } else {
                ForEach(addresses) { address in
                    VStack(alignment: .leading, spacing: 0) {
                        Text(address.label).font(.caption2).foregroundStyle(.secondary)
                        Text("\(address.ip):\(String(PhotoStore.ftpPort))")
                            .font(.caption.monospaced())
                            .textSelection(.enabled)
                    }
                }
            }

            Spacer(minLength: 8)

            ForEach(store.connectedCameras, id: \.self) { camera in
                Label(camera, systemImage: "camera.fill")
                    .font(.caption.weight(.semibold))
                    .padding(.horizontal, 8).padding(.vertical, 4)
                    .background(store.cameraColor(camera).opacity(0.25), in: Capsule())
            }

            Text("\(store.photos.count)장").font(.subheadline.monospacedDigit())

            Menu {
                Picker("카메라", selection: Binding(get: { store.cameraFilter }, set: { store.setFilter($0) })) {
                    Text("모든 카메라").tag(String?.none)
                    ForEach(store.knownCameras, id: \.self) { camera in
                        Text(camera).tag(String?.some(camera))
                    }
                }
                Toggle("새 사진 자동 표시", isOn: $store.followLatest)
                Divider()
                Button("카메라 설정 방법") { showGuide = true }
                Button("받은 사진 모두 삭제", role: .destructive) { confirmDeleteAll = true }
            } label: {
                Image(systemName: "ellipsis.circle").font(.title3)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(Color(white: 0.08))
        .task {
            // Wi-Fi나 유선 연결이 바뀔 수 있으니 주기적으로 다시 확인합니다.
            while !Task.isCancelled {
                addresses = NetworkInfo.ipv4Addresses()
                try? await Task.sleep(for: .seconds(5))
            }
        }
    }

    private var statusColor: Color {
        switch store.serverState {
        case .running: return store.connectedCameras.isEmpty ? .yellow : .green
        case .starting: return .yellow
        case .stopped: return .gray
        case .failed: return .red
        }
    }

    private var statusText: String {
        switch store.serverState {
        case .running: return store.connectedCameras.isEmpty ? "카메라 대기 중" : "수신 중"
        case .starting: return "서버 시작 중"
        case .stopped: return "서버 꺼짐"
        case .failed(let message): return "오류: \(message)"
        }
    }
}

// MARK: - 사진이 없을 때

struct EmptyState: View {
    @Binding var showGuide: Bool

    var body: some View {
        VStack(spacing: 16) {
            Image(systemName: "camera.on.rectangle")
                .font(.system(size: 56))
                .foregroundStyle(.secondary)
            Text("아직 받은 사진이 없습니다").font(.title3.weight(.semibold))
            Text("카메라의 FTP 전송 설정에 위쪽 주소와 포트(\(String(PhotoStore.ftpPort)))를 넣고 촬영하세요.")
                .multilineTextAlignment(.center)
                .foregroundStyle(.secondary)
            Button("카메라 설정 방법 보기") { showGuide = true }
                .buttonStyle(.borderedProminent)
        }
        .padding(40)
    }
}
