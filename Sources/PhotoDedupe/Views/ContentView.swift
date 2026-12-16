import SwiftUI
import DedupeCore

struct ContentView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.palette) private var p

    var body: some View {
        NavigationSplitView {
            sidebar
        } detail: {
            ZStack(alignment: .top) {
                detail
                if let text = model.banner {
                    BannerView(text: text) { model.banner = nil }
                        .padding(.top, 12)
                        .transition(.move(edge: .top).combined(with: .opacity))
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(AppBackground())
            .animation(.easeInOut(duration: 0.2), value: model.banner)
        }
        .sheet(item: $model.previewRequest) { request in
            PreviewSheet(request: request).themed()
        }
        .sheet(item: $model.reviewPlan) { plan in
            ReviewDeletionSheet(plan: plan).themed()
        }
        .alert("Delete every copy of this photo?",
               isPresented: Binding(
                   get: { model.pendingLastCopy != nil },
                   set: { if !$0 { model.pendingLastCopy = nil } }
               )) {
            Button("Delete All Copies", role: .destructive) { model.confirmDeletingLastCopy() }
            Button("Cancel", role: .cancel) { model.pendingLastCopy = nil }
        } message: {
            Text("Every image in this group would be marked for deletion. Normally at least one copy is kept. Nothing is deleted until you review and confirm.")
        }
    }

    // MARK: Sidebar

    private var sidebar: some View {
        VStack(spacing: 0) {
            brandHeader

            ScrollView {
                VStack(alignment: .leading, spacing: 3) {
                    sectionTitle("Overview")
                    row(.dashboard, "Dashboard", "square.grid.2x2")

                    sectionTitle("Scan")
                    row(.singleFolder, "Single Folder", "folder")
                    row(.twoFolders, "Compare Two Folders", "rectangle.on.rectangle")

                    sectionTitle("Review")
                    row(.results, "Results", "photo.stack", badge: model.groups.count)
                    row(.history, "History", "clock.arrow.circlepath")

                    sectionTitle("App")
                    row(.versionHistory, "Version History", "sparkles")
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
            }

            footer
        }
        .background(p.sidebar.gradient.ignoresSafeArea())
        .navigationSplitViewColumnWidth(min: 225, ideal: 245, max: 300)
    }

    private var brandHeader: some View {
        HStack(spacing: 11) {
            LogoView(size: 42)
            VStack(alignment: .leading, spacing: 1) {
                Text("Photo Dedupe")
                    .font(.system(.headline, design: .rounded).weight(.bold))
                Text("Version \(AppInfo.version)")
                    .font(.caption)
                    .tone(\.textSecondary)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 16)
        .padding(.top, 12)
        .padding(.bottom, 12)
    }

    private func sectionTitle(_ text: String) -> some View {
        Text(text.uppercased())
            .font(.caption2.weight(.bold))
            .tone(\.textTertiary)
            .padding(.horizontal, 12)
            .padding(.top, 12)
            .padding(.bottom, 3)
    }

    private func row(_ item: SidebarItem, _ title: String, _ symbol: String, badge: Int = 0) -> some View {
        SidebarRow(title: title,
                   symbol: symbol,
                   selected: (model.selection ?? .dashboard) == item,
                   badge: badge) {
            model.selection = item
        }
    }

    private var footer: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("APPEARANCE")
                .font(.caption2.weight(.bold))
                .tone(\.textTertiary)
            AppearanceSwitcher()
        }
        .padding(14)
    }

    // MARK: Detail

    @ViewBuilder
    private var detail: some View {
        switch model.selection ?? .dashboard {
        case .dashboard: DashboardView()
        case .singleFolder: ScanSetupView(kind: .single)
        case .twoFolders: ScanSetupView(kind: .two)
        case .results: ResultsView()
        case .history: HistoryView()
        case .versionHistory: VersionHistoryView()
        }
    }
}

// MARK: - Sidebar pieces

private struct SidebarRow: View {
    @Environment(\.palette) private var p
    let title: String
    let symbol: String
    let selected: Bool
    var badge: Int = 0
    let action: () -> Void

    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Image(systemName: symbol)
                    .font(.body.weight(.semibold))
                    .frame(width: 22)
                    .foregroundStyle(selected ? p.onColor : p.accent)
                Text(title)
                    .fontWeight(selected ? .semibold : .regular)
                    .lineLimit(1)
                Spacer(minLength: 4)
                if badge > 0 {
                    Text("\(badge)")
                        .font(.caption.weight(.bold))
                        .monospacedDigit()
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2)
                        .background(Capsule().fill(selected ? p.onColor.opacity(0.25) : p.accent.opacity(0.22)))
                }
            }
            .foregroundStyle(selected ? p.onColor : p.textPrimary)
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(background)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
    }

    @ViewBuilder
    private var background: some View {
        let shape = RoundedRectangle(cornerRadius: 11, style: .continuous)
        if selected {
            shape
                .fill(p.accentTone.gradient)
                .overlay(shape.strokeBorder(
                    LinearGradient(colors: [p.highlight.opacity(0.6), p.highlight.opacity(0)],
                                   startPoint: .top, endPoint: .bottom),
                    lineWidth: 1))
                .shadow(color: p.shadow.opacity(0.35), radius: 1.5, x: 0, y: 1)
                .shadow(color: p.shadow.opacity(0.25), radius: 8, x: 0, y: 4)
        } else if hovering {
            shape.fill(p.highlight.opacity(p.isDark ? 0.10 : 0.35))
        } else {
            Color.clear
        }
    }
}

/// System / Light / Dark switch, drawn as a recessed track with a raised thumb.
struct AppearanceSwitcher: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.palette) private var p

    var body: some View {
        HStack(spacing: 3) {
            ForEach(AppearanceMode.allCases) { mode in
                let active = model.appearance == mode
                Button {
                    model.appearance = mode
                } label: {
                    VStack(spacing: 2) {
                        Image(systemName: mode.symbol).font(.callout)
                        Text(mode.title).font(.caption2.weight(.medium))
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 6)
                    .foregroundStyle(active ? p.onColor : p.textSecondary)
                    .background(
                        RoundedRectangle(cornerRadius: 9, style: .continuous)
                            .fill(active ? AnyShapeStyle(p.accentTone.gradient) : AnyShapeStyle(Color.clear))
                    )
                }
                .buttonStyle(.plain)
                .help("\(mode.title) appearance")
            }
        }
        .padding(3)
        .recessed(radius: 12)
    }
}

struct BannerView: View {
    @Environment(\.palette) private var p
    let text: String
    let dismiss: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "info.circle.fill").foregroundStyle(p.accent)
            Text(text).font(.callout)
            Button(action: dismiss) {
                Image(systemName: "xmark").font(.caption.weight(.bold))
            }
            .buttonStyle(.plain)
            .tone(\.textSecondary)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .elevated(\.level3, radius: 22, depth: .high)
        .frame(maxWidth: 680)
    }
}
