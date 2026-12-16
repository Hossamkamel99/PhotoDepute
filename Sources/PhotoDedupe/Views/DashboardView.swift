import SwiftUI
import DedupeCore

struct DashboardView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.palette) private var p

    var body: some View {
        let storage = model.storage

        ScrollView {
            VStack(alignment: .leading, spacing: 26) {
                hero

                if case .scanning(let progress) = model.scanState {
                    ScanProgressCard(progress: progress) { model.cancelScan() }
                }

                LazyVGrid(columns: [GridItem(.adaptive(minimum: 250), spacing: 18)], spacing: 18) {
                    StatCard(title: "Images scanned",
                             value: model.lastScan.map { $0.imagesScanned.formatted() } ?? "—",
                             detail: model.lastScan.map { "Last scan · \(Fmt.bytes($0.bytesScanned))" } ?? "No scan yet",
                             systemImage: "photo.on.rectangle.angled", tint: \.info)
                    StatCard(title: "Duplicate groups",
                             value: storage.groupCount.formatted(),
                             detail: storage.groupCount == 0
                                ? "Nothing to review"
                                : "\(Fmt.count(storage.imageCount, "image")) involved",
                             systemImage: "square.on.square", tint: \.warn)
                    StatCard(title: "Potential savings",
                             value: Fmt.bytes(storage.recoverableBytes),
                             detail: storage.similarBytes > 0
                                ? "plus \(Fmt.bytes(storage.similarBytes)) in similar photos"
                                : "keeping the best copy of each group",
                             systemImage: "externaldrive.badge.minus", tint: \.keep)
                }

                HStack(alignment: .top, spacing: 18) {
                    ActionCard(title: "Scan Single Folder",
                               subtitle: "Find exact and visually identical photos inside one folder, including subfolders.",
                               systemImage: "folder") {
                        model.selection = .singleFolder
                    }
                    ActionCard(title: "Compare Two Folders",
                               subtitle: "Find photos that exist in both Folder A and Folder B, whatever their names or sizes.",
                               systemImage: "rectangle.on.rectangle") {
                        model.selection = .twoFolders
                    }
                }

                if !model.groups.isEmpty {
                    HStack {
                        Image(systemName: "photo.stack").foregroundStyle(p.accent)
                        Text("\(Fmt.count(model.groups.count, "duplicate group")) waiting for your review.")
                        Spacer()
                        Button("Open Results") { model.selection = .results }
                            .buttonStyle(SoftButtonStyle())
                    }
                    .cardStyle()
                }

                if !model.history.isEmpty {
                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            Text("Recent scans").font(.headline)
                            Spacer()
                            Button("Show All") { model.selection = .history }
                                .buttonStyle(SoftButtonStyle())
                        }
                        let recent = Array(model.history.prefix(3))
                        VStack(spacing: 0) {
                            ForEach(recent) { entry in
                                HistoryRow(entry: entry)
                                    .padding(.vertical, 10)
                                if entry.id != recent.last?.id {
                                    Divider().overlay(p.highlight.opacity(p.isDark ? 0.15 : 0.5))
                                }
                            }
                        }
                        .cardStyle(padding: 14)
                    }
                }
            }
            .padding(28)
            .frame(maxWidth: 980, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
        .navigationTitle("Dashboard")
    }

    private var hero: some View {
        HStack(spacing: 18) {
            LogoView(size: 76)
            VStack(alignment: .leading, spacing: 4) {
                Text("Photo Dedupe")
                    .font(.system(size: 34, weight: .bold, design: .rounded))
                Text("Find, compare and safely remove duplicate photos.")
                    .font(.title3)
                    .tone(\.textSecondary)
            }
            Spacer()
            Badge(text: "Version \(AppInfo.version)", color: p.violet, systemImage: "sparkles")
        }
    }
}

private struct ActionCard: View {
    @Environment(\.palette) private var p
    let title: String
    let subtitle: String
    let systemImage: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 10) {
                Image(systemName: systemImage)
                    .font(.system(size: 26, weight: .semibold))
                    .foregroundStyle(p.accent)
                    .frame(width: 54, height: 54)
                    .recessed(radius: 15)
                Text(title).font(.title3.weight(.semibold))
                Text(subtitle)
                    .font(.callout)
                    .tone(\.textSecondary)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                HStack(spacing: 4) {
                    Text("Start").fontWeight(.semibold)
                    Image(systemName: "arrow.right")
                }
                .font(.callout)
                .foregroundStyle(p.accent)
            }
            .frame(maxWidth: .infinity, minHeight: 190, alignment: .leading)
            .cardStyle(padding: 20, lifts: true)
        }
        .buttonStyle(.plain)
    }
}
