import SwiftUI
import AppKit
import DedupeCore

struct PreviewSheet: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.palette) private var p
    @Environment(\.dismiss) private var dismiss

    let request: PreviewRequest

    @State private var leftID: String
    @State private var rightID: String?
    @State private var sideBySide: Bool

    init(request: PreviewRequest) {
        self.request = request
        _leftID = State(initialValue: request.leftID)
        _rightID = State(initialValue: request.rightID)
        _sideBySide = State(initialValue: request.rightID != nil)
    }

    var body: some View {
        Group {
            if let group = model.group(withID: request.groupID),
               let left = group.member(withID: leftID) ?? group.members.first {
                content(group: group, left: left)
            } else {
                VStack(spacing: 12) {
                    Text("This group is no longer available.").font(.headline)
                    Button("Close") { dismiss() }
                        .buttonStyle(SoftButtonStyle())
                }
                .frame(width: 360, height: 160)
            }
        }
        .background(AppBackground())
    }

    // MARK: Layout

    private func content(group: DuplicateGroup, left: GroupMember) -> some View {
        // The right-hand image: the chosen one, or the first member different from the left one.
        let right: GroupMember? = {
            if let id = rightID, let member = group.member(withID: id) { return member }
            return group.members.first { $0.id != left.id }
        }()

        return VStack(spacing: 0) {
            controls(group: group)
            HStack(spacing: 14) {
                pane(member: left, group: group, selection: Binding(
                    get: { left.id },
                    set: { leftID = $0 }
                ))
                if sideBySide, let right {
                    pane(member: right, group: group, selection: Binding(
                        get: { right.id },
                        set: { rightID = $0 }
                    ))
                }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, sideBySide ? 8 : 16)

            if sideBySide, let right {
                differenceBar(left: left, right: right)
                    .padding(.horizontal, 16)
                    .padding(.bottom, 16)
            }
        }
        .frame(minWidth: 1000, idealWidth: 1240, minHeight: 700, idealHeight: 840)
    }

    private func controls(group: DuplicateGroup) -> some View {
        HStack(spacing: 16) {
            Picker("Mode", selection: $sideBySide) {
                Text("Single").tag(false)
                Text("Side by Side").tag(true)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .frame(width: 210)
            .disabled(group.members.count < 2)

            HStack(spacing: 8) {
                Image(systemName: "minus.magnifyingglass").tone(\.textSecondary)
                Slider(value: $model.previewZoom, in: 1...8)
                    .frame(width: 200)
                Image(systemName: "plus.magnifyingglass").tone(\.textSecondary)
                Text(String(format: "%.1f×", Double(model.previewZoom)))
                    .monospacedDigit()
                    .tone(\.textSecondary)
                    .frame(width: 44, alignment: .leading)
                Button("Fit") { model.previewZoom = 1 }
                    .buttonStyle(SoftButtonStyle())
            }
            .help("Zoom both images together: slider, trackpad pinch, or ⌘+ / ⌘− / ⌘0")

            Spacer()
            Button("Done") { dismiss() }
                .buttonStyle(ProminentButtonStyle())
                .keyboardShortcut(.cancelAction)
        }
        .padding(16)
    }

    private func pane(member: GroupMember, group: DuplicateGroup, selection: Binding<String>) -> some View {
        let image = member.image
        let decision = model.decision(for: member.id)

        return VStack(spacing: 0) {
            HStack(spacing: 8) {
                Menu {
                    ForEach(group.members) { candidate in
                        Button(candidate.image.fileName + (candidate.isReference ? "  ★ suggested" : "")) {
                            selection.wrappedValue = candidate.id
                        }
                    }
                } label: {
                    Text(image.fileName)
                        .font(.headline)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
                .menuStyle(.borderlessButton)
                .fixedSize()

                if image.role != .single {
                    Badge(text: image.role.displayName, color: image.role == .folderA ? p.info : p.violet)
                }
                if member.isReference {
                    Badge(text: "Suggested", color: p.keep, systemImage: "star.fill")
                } else {
                    KindBadge(kind: member.kind)
                }
                Spacer()
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)

            ZoomableImage(url: image.url, zoom: $model.previewZoom)
                .recessed(radius: 12)
                .padding(.horizontal, 12)

            VStack(alignment: .leading, spacing: 8) {
                Text("\(image.format) · \(image.dimensionsText) · \(Fmt.bytes(image.fileSize)) · \(Fmt.date(image.modified))")
                    .font(.callout)
                Text(image.url.path)
                    .font(.caption)
                    .tone(\.textSecondary)
                    .lineLimit(2)
                    .truncationMode(.head)
                    .textSelection(.enabled)

                HStack(spacing: 8) {
                    Button { model.toggle(.keep, for: member, in: group) } label: {
                        Label("Keep", systemImage: decision == .keep ? "checkmark.circle.fill" : "checkmark.circle")
                    }
                    .buttonStyle(DecisionButtonStyle(active: decision == .keep, kind: .keep))

                    Button { model.toggle(.delete, for: member, in: group) } label: {
                        Label("Delete", systemImage: decision == .delete ? "trash.fill" : "trash")
                    }
                    .buttonStyle(DecisionButtonStyle(active: decision == .delete, kind: .delete))

                    Button("Reveal in Finder") {
                        NSWorkspace.shared.activateFileViewerSelecting([image.url])
                    }
                    .buttonStyle(SoftButtonStyle())
                    Button("Open") { NSWorkspace.shared.open(image.url) }
                        .buttonStyle(SoftButtonStyle())
                }
            }
            .padding(14)
        }
        .frame(maxWidth: .infinity)
        .elevated(\.level1, radius: 18, depth: .mid)
    }

    private func differenceBar(left: GroupMember, right: GroupMember) -> some View {
        let l = left.image
        let r = right.image
        return HStack(alignment: .top, spacing: 26) {
            diffItem("Resolution", l.pixelWidth == r.pixelWidth && l.pixelHeight == r.pixelHeight
                     ? "Same · \(l.dimensionsText)"
                     : "\(l.dimensionsText)  vs  \(r.dimensionsText)")
            diffItem("File size",
                     "\(Fmt.bytes(l.fileSize))  vs  \(Fmt.bytes(r.fileSize))  (right is \(Fmt.signedBytes(r.fileSize - l.fileSize)))")
            diffItem("Format", l.format == r.format ? "Same · \(l.format)" : "\(l.format)  vs  \(r.format)")
            diffItem("Relationship", relationText(left, right))
            Spacer(minLength: 0)
        }
        .padding(14)
        .elevated(\.level2, radius: 14, depth: .low)
    }

    private func diffItem(_ title: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.caption).tone(\.textSecondary)
            Text(value).font(.callout)
        }
    }

    private func relationText(_ l: GroupMember, _ r: GroupMember) -> String {
        if let a = l.image.sha256, let b = r.image.sha256, a == b {
            return "Byte-identical (exact duplicates)"
        }
        if l.isReference { return "\(r.kind.title) · \(Fmt.percent(r.similarity)) vs suggested keeper" }
        if r.isReference { return "\(l.kind.title) · \(Fmt.percent(l.similarity)) vs suggested keeper" }
        return "Each compared against the suggested keeper"
    }
}

// MARK: - Zoomable image

/// Shows an image (decoded to at most 4096 px on its longest side, never the full bitmap)
/// that can be zoomed with a shared zoom factor, scrolled and pinched.
struct ZoomableImage: View {
    @Environment(\.palette) private var p
    let url: URL
    @Binding var zoom: CGFloat

    @State private var image: NSImage?
    @State private var failed = false
    @State private var pinchBase: CGFloat?

    var body: some View {
        GeometryReader { geo in
            ZStack {
                if let image {
                    let fit = fitSize(image.size, in: geo.size)
                    ScrollView([.horizontal, .vertical]) {
                        Image(nsImage: image)
                            .resizable()
                            .interpolation(zoom > 3 ? Image.Interpolation.none : Image.Interpolation.high)
                            .frame(width: fit.width * zoom, height: fit.height * zoom)
                            .frame(minWidth: geo.size.width, minHeight: geo.size.height)
                    }
                    .gesture(
                        MagnificationGesture()
                            .onChanged { value in
                                if pinchBase == nil { pinchBase = zoom }
                                zoom = min(8, max(1, (pinchBase ?? 1) * value))
                            }
                            .onEnded { _ in pinchBase = nil }
                    )
                } else if failed {
                    VStack(spacing: 6) {
                        Image(systemName: "photo.badge.exclamationmark").font(.system(size: 36))
                        Text("This image can no longer be displayed").font(.callout)
                    }
                    .foregroundStyle(p.textSecondary)
                } else {
                    ProgressView()
                }
            }
            .frame(width: geo.size.width, height: geo.size.height)
        }
        .clipped()
        .task(id: url) {
            image = nil
            failed = false
            if let loaded = await ThumbnailCache.shared.image(for: url, maxPixel: 4096) {
                image = loaded
            } else {
                failed = true
            }
        }
    }

    private func fitSize(_ size: NSSize, in box: CGSize) -> CGSize {
        guard size.width > 0, size.height > 0, box.width > 0, box.height > 0 else { return .zero }
        let scale = min(box.width / size.width, box.height / size.height)
        return CGSize(width: size.width * scale, height: size.height * scale)
    }
}
