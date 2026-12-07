import SwiftUI
import UIKit

// MARK: - 큰 미리보기

struct PhotoViewer: View {
    @EnvironmentObject private var store: PhotoStore
    let photo: Photo
    @State private var image: UIImage?

    var body: some View {
        ZStack {
            Color.black
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFit()
                    .padding(8)
            } else {
                ProgressView()
            }
        }
        .overlay(alignment: .topLeading) {
            HStack(spacing: 6) {
                Circle().fill(store.cameraColor(photo.camera)).frame(width: 8, height: 8)
                Text(photo.camera).font(.caption.weight(.bold))
                Text(photo.filename).font(.caption.monospaced()).foregroundStyle(.secondary)
            }
            .padding(.horizontal, 10).padding(.vertical, 6)
            .background(.ultraThinMaterial, in: Capsule())
            .padding(12)
        }
        .overlay(alignment: .bottom) {
            HStack {
                Button { store.step(-1) } label: { Image(systemName: "chevron.left") }
                Spacer()
                if !store.followLatest {
                    Button {
                        if let last = store.visiblePhotos.last { store.select(last) }
                    } label: {
                        Label("최신 사진으로", systemImage: "forward.end.fill")
                    }
                }
                Spacer()
                Button { store.step(1) } label: { Image(systemName: "chevron.right") }
            }
            .font(.title3.weight(.semibold))
            .buttonStyle(.bordered)
            .padding(12)
        }
        .contentShape(Rectangle())
        .gesture(
            DragGesture(minimumDistance: 30).onEnded { value in
                if value.translation.width < -60 { store.step(1) }
                if value.translation.width > 60 { store.step(-1) }
            }
        )
        .task(id: photo.url) {
            let url = photo.url
            let loaded = await Task.detached(priority: .userInitiated) {
                ImageTools.downsampled(url, maxPixel: 2560).map { UIImage(cgImage: $0) }
            }.value
            image = loaded
        }
    }
}

// MARK: - 오른쪽 정보 패널

struct InfoPanel: View {
    @EnvironmentObject private var store: PhotoStore
    @Binding var showFullResolution: Bool
    @State private var histogram: Histogram?

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            if let photo = store.selectedPhoto {
                HistogramView(histogram: histogram)
                    .frame(height: 110)
                    .task(id: photo.url) {
                        let url = photo.url
                        histogram = await Task.detached(priority: .utility) {
                            ImageTools.downsampled(url, maxPixel: 400).flatMap(ImageTools.histogram(of:))
                        }.value
                    }

                if let histogram, histogram.clippedHighlights > 0.01 || histogram.clippedShadows > 0.01 {
                    VStack(alignment: .leading, spacing: 2) {
                        if histogram.clippedHighlights > 0.01 {
                            Label(String(format: "하이라이트 클리핑 %.1f%%", histogram.clippedHighlights * 100),
                                  systemImage: "exclamationmark.triangle.fill")
                        }
                        if histogram.clippedShadows > 0.01 {
                            Label(String(format: "섀도 클리핑 %.1f%%", histogram.clippedShadows * 100),
                                  systemImage: "exclamationmark.triangle")
                        }
                    }
                    .font(.caption)
                    .foregroundStyle(.orange)
                }

                ExposureSummary(info: photo.info)

                RatingView(rating: store.rating(of: photo)) { store.setRating($0, for: photo) }

                DetailRows(photo: photo)

                HStack {
                    Button {
                        showFullResolution = true
                    } label: {
                        Label("100% 보기", systemImage: "plus.magnifyingglass")
                    }
                    ShareLink(item: photo.url) {
                        Label("공유", systemImage: "square.and.arrow.up")
                    }
                }
                .buttonStyle(.bordered)

                Button(role: .destructive) {
                    store.delete(photo)
                } label: {
                    Label("이 사진 삭제", systemImage: "trash")
                }
                .buttonStyle(.bordered)
            } else {
                Text("선택한 사진 없음").foregroundStyle(.secondary)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct ExposureSummary: View {
    let info: PhotoInfo?

    var body: some View {
        let items = [info?.shutter, info?.aperture, info?.iso, info?.focalLength].map { $0 ?? "–" }
        HStack(spacing: 0) {
            ForEach(Array(items.enumerated()), id: \.offset) { _, value in
                Text(value)
                    .font(.callout.weight(.semibold).monospacedDigit())
                    .frame(maxWidth: .infinity)
            }
        }
        .padding(.vertical, 8)
        .background(Color(white: 0.14), in: RoundedRectangle(cornerRadius: 8))
    }
}

struct DetailRows: View {
    let photo: Photo

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            row("카메라", photo.info?.cameraModel)
            row("렌즈", photo.info?.lens)
            row("노출 보정", photo.info?.exposureBias)
            row("촬영 시각", photo.info?.captureDate)
            row("크기", photo.info?.pixelSize)
            row("파일", photo.info?.fileSize)
            row("수신", photo.receivedAt.formatted(date: .omitted, time: .standard))
        }
        .font(.caption)
    }

    @ViewBuilder
    private func row(_ title: String, _ value: String?) -> some View {
        HStack(alignment: .top) {
            Text(title).foregroundStyle(.secondary).frame(width: 64, alignment: .leading)
            Text(value ?? "–").textSelection(.enabled)
        }
    }
}

struct RatingView: View {
    let rating: Int
    let onSelect: (Int) -> Void

    var body: some View {
        HStack(spacing: 6) {
            ForEach(1...5, id: \.self) { value in
                Button {
                    onSelect(value)
                } label: {
                    Image(systemName: value <= rating ? "star.fill" : "star")
                        .font(.title3)
                        .foregroundStyle(value <= rating ? Color.yellow : Color.secondary)
                }
                .buttonStyle(.plain)
            }
        }
    }
}

// MARK: - 히스토그램

struct HistogramView: View {
    let histogram: Histogram?

    var body: some View {
        Canvas { context, size in
            context.fill(Path(CGRect(origin: .zero, size: size)), with: .color(Color(white: 0.12)))
            guard let histogram else { return }
            let channels: [([Float], Color)] = [
                (histogram.luma, Color(white: 0.55)),
                (histogram.red, .red),
                (histogram.green, .green),
                (histogram.blue, .blue)
            ]
            for (values, color) in channels {
                var path = Path()
                path.move(to: CGPoint(x: 0, y: size.height))
                for (index, value) in values.enumerated() {
                    let x = size.width * CGFloat(index) / 255
                    let y = size.height * (1 - CGFloat(value))
                    path.addLine(to: CGPoint(x: x, y: y))
                }
                path.addLine(to: CGPoint(x: size.width, y: size.height))
                path.closeSubpath()
                context.blendMode = .screen
                context.fill(path, with: .color(color.opacity(0.55)))
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 8))
    }
}

// MARK: - 아래 필름스트립

struct Filmstrip: View {
    @EnvironmentObject private var store: PhotoStore

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(spacing: 6) {
                    ForEach(store.visiblePhotos) { photo in
                        FilmstripCell(photo: photo,
                                      isSelected: photo.id == store.selectedID,
                                      color: store.cameraColor(photo.camera),
                                      rating: store.rating(of: photo))
                            .id(photo.id)
                            .onTapGesture { store.select(photo) }
                    }
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 8)
            }
            .onChange(of: store.selectedID) { _, id in
                guard let id else { return }
                withAnimation(.easeOut(duration: 0.2)) { proxy.scrollTo(id, anchor: .center) }
            }
        }
    }
}

struct FilmstripCell: View {
    let photo: Photo
    let isSelected: Bool
    let color: Color
    let rating: Int

    var body: some View {
        ZStack(alignment: .bottomLeading) {
            Group {
                if let thumbnail = photo.thumbnail {
                    Image(uiImage: thumbnail).resizable().scaledToFill()
                } else {
                    Color(white: 0.15).overlay(ProgressView().controlSize(.small))
                }
            }
            .frame(width: 128, height: 92)
            .clipped()

            HStack(spacing: 3) {
                Rectangle().fill(color).frame(width: 4, height: 12)
                if rating > 0 {
                    Text(String(repeating: "★", count: rating))
                        .font(.system(size: 9))
                        .foregroundStyle(.yellow)
                }
            }
            .padding(4)
        }
        .overlay(
            RoundedRectangle(cornerRadius: 4)
                .stroke(isSelected ? Color.white : Color.clear, lineWidth: 2)
        )
        .clipShape(RoundedRectangle(cornerRadius: 4))
    }
}

// MARK: - 100% 보기 (초점 확인용)

struct FullResolutionView: View {
    let url: URL
    @Environment(\.dismiss) private var dismiss
    @Environment(\.displayScale) private var displayScale
    @State private var image: UIImage?

    var body: some View {
        ZStack(alignment: .topTrailing) {
            Color.black.ignoresSafeArea()
            if let image {
                ScrollView([.horizontal, .vertical]) {
                    // 사진 1픽셀 = 화면 1픽셀
                    Image(uiImage: image)
                        .resizable()
                        .frame(width: image.size.width * image.scale / displayScale,
                               height: image.size.height * image.scale / displayScale)
                }
                .defaultScrollAnchor(.center)
            } else {
                ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            Button {
                dismiss()
            } label: {
                Image(systemName: "xmark.circle.fill").font(.largeTitle)
            }
            .padding(20)
        }
        .task {
            let url = url
            image = await Task.detached(priority: .userInitiated) {
                // 원본 크기로 디코딩(회전 정보 반영).
                ImageTools.downsampled(url, maxPixel: 12_000).map { UIImage(cgImage: $0) }
            }.value
        }
    }
}
