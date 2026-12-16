import SwiftUI
import DedupeCore

struct HistoryView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.palette) private var p

    var body: some View {
        VStack(spacing: 0) {
            if model.history.isEmpty {
                VStack(spacing: 12) {
                    Image(systemName: "clock.arrow.circlepath")
                        .font(.system(size: 46))
                        .foregroundStyle(p.accent)
                        .frame(width: 92, height: 92)
                        .recessed(radius: 26)
                    Text("No scans yet").font(.title3.weight(.semibold))
                    Text("Completed scans appear here so you can run them again.")
                        .tone(\.textSecondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVStack(spacing: 14) {
                        ForEach(model.history) { entry in
                            HistoryRow(entry: entry)
                                .cardStyle(padding: 14, lifts: true)
                        }
                    }
                    .padding(24)
                    .frame(maxWidth: 980)
                    .frame(maxWidth: .infinity)
                }
            }

            HStack {
                Text("Fingerprint cache: \(Fmt.bytes(model.cacheBytes))")
                    .font(.callout)
                    .tone(\.textSecondary)
                    .help("Cached fingerprints let unchanged photos be skipped on the next scan. Safe to clear.")
                Spacer()
                Button("Clear Cache") { model.clearCache() }
                    .buttonStyle(SoftButtonStyle())
                Button("Clear History") { model.clearHistory() }
                    .buttonStyle(SoftButtonStyle(textColor: \.delete))
                    .disabled(model.history.isEmpty)
            }
            .padding(14)
            .background(p.sidebar.gradient)
        }
        .navigationTitle("History")
    }
}

struct HistoryRow: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.palette) private var p
    let entry: ScanHistoryEntry

    private var title: String {
        entry.folderPaths
            .map { ($0 as NSString).lastPathComponent }
            .joined(separator: "  ↔  ")
    }

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: entry.kind == .single ? "folder" : "rectangle.on.rectangle")
                .font(.title2)
                .foregroundStyle(p.accent)
                .frame(width: 44, height: 44)
                .recessed(radius: 12)
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.headline).lineLimit(1)
                Text(entry.folderPaths.joined(separator: "  •  "))
                    .font(.caption)
                    .tone(\.textSecondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                Text("\(Fmt.date(entry.date)) · \(Fmt.count(entry.imagesScanned, "image")) · \(Fmt.count(entry.groupCount, "group")) · \(Fmt.bytes(entry.recoverableBytes)) recoverable · \(Fmt.duration(entry.duration))")
                    .font(.caption)
                    .tone(\.textTertiary)
            }
            Spacer()
            Button("Scan Again") { model.prepareRescan(entry) }
                .buttonStyle(SoftButtonStyle())
                .disabled(model.isScanning)
        }
    }
}
