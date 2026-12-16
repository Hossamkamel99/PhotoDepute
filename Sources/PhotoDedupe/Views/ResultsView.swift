import SwiftUI
import DedupeCore

private struct ContentWidthKey: PreferenceKey {
    static var defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = max(value, nextValue())
    }
}

struct ResultsView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.palette) private var p

    /// Width of the scrolling area, measured so the grid never gets cards narrower than ~236 pt.
    @State private var contentWidth: CGFloat = 1000

    private let minimumCardWidth: CGFloat = 236
    private let gap: CGFloat = 16

    /// The requested photos-per-row, reduced if the window is too narrow to fit that many.
    private func effectiveColumns(for width: CGFloat) -> Int {
        let usable = width - 44 /* scroll padding */ - 36 /* group card padding */
        let fit = max(1, Int((usable + gap) / (minimumCardWidth + gap)))
        return max(1, min(model.cardColumns, fit))
    }

    var body: some View {
        let storage = model.storage
        let columns = effectiveColumns(for: contentWidth)

        VStack(spacing: 0) {
            if model.groups.isEmpty {
                emptyState
            } else {
                header(storage)
                ScrollView {
                    LazyVStack(spacing: 20) {
                        if model.visibleGroups.isEmpty {
                            Text("No groups match this filter.")
                                .tone(\.textSecondary)
                                .padding(.top, 40)
                        }
                        ForEach(model.visibleGroups, id: \.group.id) { item in
                            GroupCardView(number: item.number, group: item.group, columns: columns)
                        }
                        if !model.issues.isEmpty { IssuesSection() }
                    }
                    .padding(22)
                    .background(
                        GeometryReader { proxy in
                            Color.clear.preference(key: ContentWidthKey.self, value: proxy.size.width)
                        }
                    )
                }
                .onPreferenceChange(ContentWidthKey.self) { width in
                    if width > 0 { contentWidth = width }
                }
                .simultaneousGesture(pinchToZoom)
                footer(storage)
            }
        }
        .navigationTitle("Results")
    }

    /// Pinch out on the trackpad = zoom in (bigger cards, fewer per row); pinch in = zoom out.
    private var pinchToZoom: some Gesture {
        MagnificationGesture()
            .onEnded { scale in
                if scale > 1.25 {
                    model.zoomIn()
                } else if scale < 0.8 {
                    model.zoomOut()
                }
            }
    }

    // MARK: Header

    private func header(_ storage: StorageSummary) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 14) {
                SummaryTile(title: "Duplicate groups",
                            value: storage.groupCount.formatted(),
                            detail: Fmt.count(storage.imageCount, "image"))
                SummaryTile(title: "Size of all images in groups",
                            value: Fmt.bytes(storage.totalBytesInGroups),
                            detail: "including the copies you keep")
                SummaryTile(title: "Recoverable",
                            value: Fmt.bytes(storage.recoverableBytes),
                            detail: storage.similarBytes > 0
                                ? "+ \(Fmt.bytes(storage.similarBytes)) in similar photos"
                                : "exact, identical & edited versions, keeping one",
                            tint: \.keep)
                SummaryTile(title: "Selected for deletion",
                            value: Fmt.bytes(storage.selectedBytes),
                            detail: Fmt.count(storage.selectedCount, "file"),
                            tint: storage.selectedCount > 0 ? \Palette.delete : \Palette.textSecondary)
            }

            HStack(spacing: 14) {
                Picker("Show", selection: $model.filter) {
                    ForEach(ResultFilter.allCases) { filter in
                        Text("\(filter.rawValue) (\(model.count(for: filter)))").tag(filter)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(maxWidth: 420)

                Spacer()

                ZoomControl()

                Menu {
                    Button("Apply Suggestions to Exact & Identical Groups") {
                        model.applySuggestionsToCertainGroups()
                    }
                    Divider()
                    Button("Clear All Decisions") { model.clearDecisions() }
                        .disabled(model.decisions.isEmpty)
                } label: {
                    Label("Suggestions", systemImage: "wand.and.stars")
                }
                .menuStyle(.borderedButton)
                .fixedSize()
                .help("Suggestions only pre-select KEEP/DELETE. Nothing is deleted until you review and confirm.")
            }
        }
        .padding(.horizontal, 22)
        .padding(.vertical, 14)
    }

    // MARK: Footer

    private func footer(_ storage: StorageSummary) -> some View {
        HStack(spacing: 14) {
            if storage.selectedCount == 0 {
                Label("Nothing selected. Choose KEEP or DELETE on each photo, or apply suggestions.",
                      systemImage: "hand.point.up.left")
                    .tone(\.textSecondary)
            } else {
                Label("\(Fmt.count(storage.selectedCount, "file")) selected · frees \(Fmt.bytes(storage.selectedBytes))",
                      systemImage: "trash")
                    .font(.headline)
            }
            Spacer()
            Button("Clear Decisions") { model.clearDecisions() }
                .buttonStyle(SoftButtonStyle())
                .disabled(model.decisions.isEmpty)
            Button {
                model.prepareReview()
            } label: {
                Label("Review & Delete…", systemImage: "checklist")
            }
            .buttonStyle(ProminentButtonStyle(tone: \.deleteTone))
            .disabled(storage.selectedCount == 0)
        }
        .padding(.horizontal, 22)
        .padding(.vertical, 12)
        .background(
            p.sidebar.gradient
                .overlay(alignment: .top) {
                    Rectangle().fill(p.highlight.opacity(p.isDark ? 0.18 : 0.6)).frame(height: 1)
                }
        )
    }

    // MARK: Empty state

    private var emptyState: some View {
        VStack(spacing: 14) {
            Spacer()
            if let scan = model.lastScan {
                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: 50))
                    .foregroundStyle(p.keep)
                    .frame(width: 104, height: 104)
                    .recessed(radius: 30)
                Text("No duplicates found").font(.title2.weight(.semibold))
                Text("\(Fmt.count(scan.imagesScanned, "image")) scanned in \(Fmt.duration(scan.duration)).")
                    .tone(\.textSecondary)
                if model.resultsKind == .two {
                    Text("None of the photos in the two folders match each other.")
                        .tone(\.textSecondary)
                }
            } else {
                Image(systemName: "photo.stack")
                    .font(.system(size: 50))
                    .foregroundStyle(p.accent)
                    .frame(width: 104, height: 104)
                    .recessed(radius: 30)
                Text("No results yet").font(.title2.weight(.semibold))
                Text("Run a scan to see duplicate photos here.").tone(\.textSecondary)
                Button("Go to Dashboard") { model.selection = .dashboard }
                    .buttonStyle(SoftButtonStyle())
            }
            if !model.issues.isEmpty {
                IssuesSection().frame(maxWidth: 640).padding(.top, 10)
            }
            Spacer()
        }
        .frame(maxWidth: .infinity)
    }
}

// MARK: - Zoom control

/// "Photos per row" zoom: left = zoomed out (6 small cards per row), right = zoomed in (1 large card).
struct ZoomControl: View {
    @EnvironmentObject private var model: AppModel

    private var sliderValue: Binding<Double> {
        Binding(
            get: { Double(AppModel.columnRange.upperBound + 1 - model.cardColumns) },
            set: { model.setColumns(AppModel.columnRange.upperBound + 1 - Int($0.rounded())) }
        )
    }

    var body: some View {
        HStack(spacing: 8) {
            Button { model.zoomOut() } label: {
                Image(systemName: "minus.magnifyingglass")
            }
            .buttonStyle(.plain)
            .help("Zoom out: smaller cards, more per row  (⌘−)")

            Slider(value: sliderValue, in: 1...Double(AppModel.columnRange.upperBound), step: 1)
                .frame(width: 110)

            Button { model.zoomIn() } label: {
                Image(systemName: "plus.magnifyingglass")
            }
            .buttonStyle(.plain)
            .help("Zoom in: bigger cards, fewer per row  (⌘+)")

            Text("\(model.cardColumns) per row")
                .font(.callout)
                .monospacedDigit()
                .tone(\.textSecondary)
                .frame(width: 74, alignment: .leading)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .recessed(radius: 11)
        .help("Pinch on the trackpad or press ⌘+ / ⌘− / ⌘0 to zoom the cards")
    }
}

// MARK: - Pieces

private struct SummaryTile: View {
    @Environment(\.palette) private var p
    let title: String
    let value: String
    var detail: String
    var tint: KeyPath<Palette, Color> = \.textPrimary

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title).font(.caption).tone(\.textSecondary).lineLimit(1)
            Text(value)
                .font(.system(.title2, design: .rounded).weight(.bold))
                .monospacedDigit()
                .foregroundStyle(p[keyPath: tint])
            Text(detail).font(.caption).tone(\.textTertiary).lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .cardStyle(padding: 13)
    }
}

/// Lists files that could not be read, so nothing fails silently.
struct IssuesSection: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        DisclosureGroup {
            VStack(alignment: .leading, spacing: 8) {
                ForEach(model.issues) { issue in
                    VStack(alignment: .leading, spacing: 1) {
                        Text((issue.path as NSString).lastPathComponent).font(.callout)
                        Text(issue.path)
                            .font(.caption)
                            .tone(\.textSecondary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                        Text(issue.message).font(.caption).tone(\.warn)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.top, 8)
        } label: {
            Label("\(Fmt.count(model.issues.count, "file")) skipped or reported during the scan",
                  systemImage: "exclamationmark.triangle")
                .tone(\.warn)
        }
        .cardStyle()
    }
}
