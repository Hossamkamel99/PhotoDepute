import SwiftUI
import AppKit
import DedupeCore

struct ScanSetupView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.palette) private var p
    let kind: ScanKind

    private var canStart: Bool {
        guard !model.isScanning else { return false }
        switch kind {
        case .single:
            return model.folders[.single] != nil
        case .two:
            guard let a = model.folders[.a], let b = model.folders[.b] else { return false }
            return a.resolvingSymlinksInPath().path != b.resolvingSymlinksInPath().path
        }
    }

    private var sameFolderChosen: Bool {
        guard kind == .two, let a = model.folders[.a], let b = model.folders[.b] else { return false }
        return a.resolvingSymlinksInPath().path == b.resolvingSymlinksInPath().path
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(kind == .single ? "Scan Single Folder" : "Compare Two Folders")
                        .font(.system(size: 30, weight: .bold, design: .rounded))
                    Text(kind == .single
                         ? "Finds exact copies and photos that look identical, even with different names, sizes or formats."
                         : "Finds photos that exist in both folders. You then choose which copy to keep.")
                        .font(.title3)
                        .tone(\.textSecondary)
                }

                if kind == .single {
                    FolderPickerCard(slot: .single, title: "Folder to scan", badge: nil)
                } else {
                    HStack(alignment: .top, spacing: 16) {
                        FolderPickerCard(slot: .a, title: "Folder A", badge: "A")
                        Image(systemName: "arrow.left.arrow.right")
                            .font(.title2)
                            .tone(\.textSecondary)
                            .padding(.top, 44)
                        FolderPickerCard(slot: .b, title: "Folder B", badge: "B")
                    }
                    if sameFolderChosen {
                        Label("Folder A and Folder B are the same folder. Choose two different folders.",
                              systemImage: "exclamationmark.triangle.fill")
                            .tone(\.warn)
                    }
                }

                optionsCard

                HStack(spacing: 12) {
                    Button {
                        model.startScan(kind)
                    } label: {
                        Label(model.isScanning ? "Scanning…" : "Start Scan", systemImage: "magnifyingglass")
                            .frame(minWidth: 110)
                    }
                    .buttonStyle(ProminentButtonStyle())
                    .keyboardShortcut(.defaultAction)
                    .disabled(!canStart)

                    if !model.groups.isEmpty && !model.isScanning {
                        Button("Open Previous Results") { model.selection = .results }
                            .buttonStyle(SoftButtonStyle())
                    }
                }

                switch model.scanState {
                case .scanning(let progress):
                    ScanProgressCard(progress: progress) { model.cancelScan() }
                case .failed(let message):
                    Label(message, systemImage: "xmark.octagon.fill")
                        .tone(\.delete)
                        .cardStyle()
                case .idle:
                    EmptyView()
                }
            }
            .padding(28)
            .frame(maxWidth: 920, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
        .navigationTitle(kind == .single ? "Scan Single Folder" : "Compare Two Folders")
    }

    private var optionsCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Options").font(.headline)

            Toggle("Include subfolders", isOn: $model.recursive)

            Toggle("Also group look-alike neighbouring shots (burst photos, near-identical frames)",
                   isOn: $model.includeSimilar)

            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text("How alike neighbouring shots must be")
                    Spacer()
                    Text("\(Int(model.minimumSimilarity))%")
                        .monospacedDigit()
                        .tone(\.textSecondary)
                }
                Slider(value: $model.minimumSimilarity, in: 75...98, step: 1)
                    .disabled(!model.includeSimilar)
                Text("Higher = stricter. Copies, re-saves, edited and cropped versions (also IMG_E1234 ↔ IMG_1234) are always found, whatever this is set to. It only decides how similar two different shots of a scene must be. Every match is checked on the pixels, so a low setting no longer pulls in unrelated photos.")
                    .font(.caption)
                    .tone(\.textTertiary)
            }
            .opacity(model.includeSimilar ? 1 : 0.45)
        }
        .cardStyle(padding: 18)
    }
}

// MARK: - Folder picker

struct FolderPickerCard: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.palette) private var p
    let slot: FolderSlot
    let title: String
    let badge: String?

    @State private var isTargeted = false

    var body: some View {
        let url = model.folders[slot]

        VStack(alignment: .leading, spacing: 12) {
            HStack {
                if let badge {
                    Badge(text: badge, color: slot == .a ? p.info : p.violet)
                }
                Text(title).font(.headline)
                Spacer()
                if url != nil {
                    Button("Clear") { model.clearFolder(slot) }
                        .buttonStyle(.link)
                        .disabled(model.isScanning)
                }
            }

            Group {
                if let url {
                    HStack(spacing: 10) {
                        Image(nsImage: NSWorkspace.shared.icon(forFile: url.path))
                            .resizable()
                            .frame(width: 38, height: 38)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(url.lastPathComponent).font(.title3.weight(.medium)).lineLimit(1)
                            Text(url.deletingLastPathComponent().path)
                                .font(.caption)
                                .tone(\.textSecondary)
                                .lineLimit(2)
                                .truncationMode(.head)
                        }
                        Spacer(minLength: 0)
                    }
                } else {
                    VStack(spacing: 6) {
                        Image(systemName: "folder.badge.plus").font(.system(size: 28))
                        Text("Drop a folder here, or choose one").font(.callout)
                    }
                    .tone(\.textSecondary)
                    .frame(maxWidth: .infinity, minHeight: 44)
                }
            }
            .padding(12)
            .frame(maxWidth: .infinity)
            .recessed(radius: 12)

            Button(url == nil ? "Choose Folder…" : "Change…") { model.chooseFolder(slot) }
                .buttonStyle(SoftButtonStyle())
                .disabled(model.isScanning)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .cardStyle(padding: 18)
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(p.accent, lineWidth: isTargeted ? 2.5 : 0)
        )
        .dropDestination(for: URL.self) { urls, _ in
            guard !model.isScanning, let first = urls.first else { return false }
            var isDirectory: ObjCBool = false
            guard FileManager.default.fileExists(atPath: first.path, isDirectory: &isDirectory),
                  isDirectory.boolValue else { return false }
            model.setFolder(first, for: slot)
            return true
        } isTargeted: { isTargeted = $0 }
    }
}

// MARK: - Progress

struct ScanProgressCard: View {
    let progress: ScanProgress
    let cancel: () -> Void

    private var title: String {
        switch progress.phase {
        case .discovering: return "Looking for images…"
        case .analyzing: return "Analysing images…"
        case .grouping: return "Comparing names, times and fingerprints…"
        case .verifying: return "Checking matches on the pixels…"
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(title).font(.headline)
                Spacer()
                Button("Cancel", role: .cancel, action: cancel)
                    .buttonStyle(SoftButtonStyle(textColor: \.delete))
            }

            if (progress.phase == .analyzing || progress.phase == .verifying) && progress.total > 0 {
                ProgressView(value: progress.fraction)
            } else {
                ProgressView().progressViewStyle(.linear)
            }

            HStack {
                if progress.total > 0 {
                    Text("\(progress.processed.formatted()) of \(progress.total.formatted()) \(progress.phase == .verifying ? "pairs" : "images")")
                        .monospacedDigit()
                }
                Spacer()
                if progress.cacheHits > 0 {
                    Text("\(progress.cacheHits.formatted()) from cache").tone(\.textSecondary)
                }
                if progress.skipped > 0 {
                    Text("\(progress.skipped.formatted()) skipped").tone(\.warn)
                }
            }
            .font(.callout)

            if !progress.currentFile.isEmpty {
                Text(progress.currentFile)
                    .font(.caption)
                    .tone(\.textTertiary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
        }
        .cardStyle(padding: 18)
    }
}
