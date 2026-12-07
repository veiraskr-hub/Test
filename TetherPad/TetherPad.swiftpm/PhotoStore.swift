import Foundation
import SwiftUI
import UIKit

struct Photo: Identifiable, Equatable {
    let id = UUID()
    var url: URL
    let camera: String
    let receivedAt: Date
    var thumbnail: UIImage?
    var info: PhotoInfo?

    var filename: String { url.lastPathComponent }
    /// 별점 저장 키(카메라/파일명).
    var ratingKey: String { "\(camera)/\(filename)" }
}

/// 받은 사진 목록과 FTP 서버 상태를 화면에 연결합니다.
@MainActor
final class PhotoStore: ObservableObject {
    nonisolated static let ftpPort: UInt16 = 2121

    @Published private(set) var photos: [Photo] = []
    @Published var selectedID: Photo.ID?
    @Published var followLatest = true
    @Published var cameraFilter: String?
    @Published private(set) var serverState: FTPServer.State = .stopped
    @Published private(set) var connectedCameras: [String] = []
    @Published private(set) var ratings: [String: Int]

    let incomingURL: URL
    private let server: FTPServer
    private static let ratingsKey = "ratings"

    init() {
        let documents = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        incomingURL = documents.appendingPathComponent("Incoming", isDirectory: true)
        try? FileManager.default.createDirectory(at: incomingURL, withIntermediateDirectories: true)
        ratings = UserDefaults.standard.dictionary(forKey: Self.ratingsKey) as? [String: Int] ?? [:]
        server = FTPServer(port: Self.ftpPort, rootURL: incomingURL)

        server.onStateChange = { [weak self] state in
            Task { @MainActor in self?.serverState = state }
        }
        server.onClientsChanged = { [weak self] names in
            Task { @MainActor in self?.connectedCameras = names }
        }
        server.onFileReceived = { [weak self] url, camera in
            Task { @MainActor in self?.add(url: url, camera: camera, date: Date(), isNew: true) }
        }
        server.onFileRenamed = { [weak self] from, to in
            Task { @MainActor in self?.renamed(from: from, to: to) }
        }

        loadExistingPhotos()
    }

    func startServer() {
        server.start()
    }

    // MARK: 목록

    /// 지금까지 사진을 보낸 카메라(필터 메뉴용).
    var knownCameras: [String] {
        Array(Set(photos.map(\.camera))).sorted()
    }

    var visiblePhotos: [Photo] {
        guard let cameraFilter else { return photos }
        return photos.filter { $0.camera == cameraFilter }
    }

    var selectedPhoto: Photo? {
        guard let selectedID else { return nil }
        return photos.first { $0.id == selectedID }
    }

    func cameraColor(_ camera: String) -> Color {
        let palette: [Color] = [.orange, .cyan, .pink, .green, .yellow, .purple]
        let index = knownCameras.firstIndex(of: camera) ?? 0
        return palette[index % palette.count]
    }

    func select(_ photo: Photo) {
        selectedID = photo.id
        followLatest = photo.id == visiblePhotos.last?.id
    }

    /// 이전/다음 사진으로 이동(스와이프, 화살표 버튼).
    func step(_ offset: Int) {
        let list = visiblePhotos
        guard !list.isEmpty else { return }
        let current = list.firstIndex { $0.id == selectedID } ?? (list.count - 1)
        let next = min(max(current + offset, 0), list.count - 1)
        select(list[next])
    }

    func setFilter(_ camera: String?) {
        cameraFilter = camera
        if let selected = selectedPhoto, camera == nil || selected.camera == camera { return }
        selectedID = visiblePhotos.last?.id
    }

    // MARK: 별점

    func rating(of photo: Photo) -> Int {
        ratings[photo.ratingKey] ?? 0
    }

    func setRating(_ value: Int, for photo: Photo) {
        let newValue = rating(of: photo) == value ? 0 : value // 같은 별을 다시 누르면 해제
        ratings[photo.ratingKey] = newValue == 0 ? nil : newValue
        UserDefaults.standard.set(ratings, forKey: Self.ratingsKey)
    }

    // MARK: 삭제

    func deleteAll() {
        let fm = FileManager.default
        for url in (try? fm.contentsOfDirectory(at: incomingURL, includingPropertiesForKeys: nil)) ?? [] {
            try? fm.removeItem(at: url)
        }
        photos.removeAll()
        selectedID = nil
        ratings.removeAll()
        UserDefaults.standard.set(ratings, forKey: Self.ratingsKey)
    }

    func delete(_ photo: Photo) {
        try? FileManager.default.removeItem(at: photo.url)
        let list = visiblePhotos
        let index = list.firstIndex { $0.id == photo.id }
        photos.removeAll { $0.id == photo.id }
        ratings[photo.ratingKey] = nil
        UserDefaults.standard.set(ratings, forKey: Self.ratingsKey)
        if selectedID == photo.id {
            let remaining = visiblePhotos
            if let index, !remaining.isEmpty {
                selectedID = remaining[min(index, remaining.count - 1)].id
            } else {
                selectedID = nil
            }
        }
    }

    // MARK: 수신 처리

    private func add(url: URL, camera: String, date: Date, isNew: Bool) {
        guard ImageTools.isImage(url) else { return }
        let photo = Photo(url: url, camera: camera, receivedAt: date)
        photos.append(photo)

        if isNew, followLatest, cameraFilter == nil || cameraFilter == camera {
            selectedID = photo.id
        } else if selectedID == nil {
            selectedID = photo.id
        }
        loadDetails(for: photo.id, url: url)
    }

    private func renamed(from: URL, to: URL) {
        if let index = photos.firstIndex(where: { $0.url == from }) {
            photos[index].url = to
        } else {
            add(url: to, camera: to.deletingLastPathComponent().lastPathComponent, date: Date(), isNew: true)
        }
    }

    private func loadDetails(for id: Photo.ID, url: URL) {
        Task.detached(priority: .userInitiated) { [weak self] in
            let thumbnail = ImageTools.downsampled(url, maxPixel: 240).map { UIImage(cgImage: $0) }
            let info = ImageTools.info(for: url)
            await self?.applyDetails(id: id, thumbnail: thumbnail, info: info)
        }
    }

    private func applyDetails(id: Photo.ID, thumbnail: UIImage?, info: PhotoInfo) {
        guard let index = photos.firstIndex(where: { $0.id == id }) else { return }
        photos[index].thumbnail = thumbnail
        photos[index].info = info
    }

    /// 앱을 다시 열었을 때 이전에 받은 사진을 불러옵니다.
    private func loadExistingPhotos() {
        let fm = FileManager.default
        let keys: [URLResourceKey] = [.creationDateKey]
        var found: [(URL, String, Date)] = []
        for cameraDir in (try? fm.contentsOfDirectory(at: incomingURL, includingPropertiesForKeys: nil)) ?? [] {
            let camera = cameraDir.lastPathComponent
            let files = (try? fm.contentsOfDirectory(at: cameraDir, includingPropertiesForKeys: keys,
                                                     options: [.skipsHiddenFiles])) ?? []
            for file in files where ImageTools.isImage(file) {
                let date = (try? file.resourceValues(forKeys: Set(keys)))?.creationDate ?? .distantPast
                found.append((file, camera, date))
            }
        }
        for (url, camera, date) in found.sorted(by: { $0.2 < $1.2 }) {
            add(url: url, camera: camera, date: date, isNew: false)
        }
        selectedID = photos.last?.id
    }
}
