import SwiftUI
import DedupeCore

/// Step 1 of 2 before anything is deleted: a full review of what will be moved to the Trash and
/// what stays. Step 2 is the confirmation dialog raised by the red button.
struct ReviewDeletionSheet: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.palette) private var p
    let plan: DeletionPlan

    @State private var confirming = false

    private var isWorking: Bool {
        if case .working = model.deletionPhase { return true }
        return false
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            switch model.deletionPhase {
            case .review: reviewList
            case .working: workingView
            case .done(let report): resultView(report)
            }
            footer
        }
        .frame(width: 780, height: 680)
        .background(AppBackground())
        .interactiveDismissDisabled(isWorking)
        .confirmationDialog(
            "Move \(Fmt.count(plan.filesToTrash.count, "file")) to the Trash?",
            isPresented: $confirming,
            titleVisibility: .visible
        ) {
            Button("Move to Trash", role: .destructive) { model.executeDeletion(plan) }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("\(Fmt.bytes(plan.totalBytes)) will be moved to the Trash. You can restore them from the Trash in Finder. The images you kept are not touched.")
        }
    }

    // MARK: Header

    @ViewBuilder
    private var header: some View {
        VStack(alignment: .leading, spacing: 6) {
            switch model.deletionPhase {
            case .review:
                Text("Review before deleting")
                    .font(.system(size: 24, weight: .bold, design: .rounded))
                Text("\(Fmt.count(plan.filesToTrash.count, "file")) · \(Fmt.bytes(plan.totalBytes)) will be moved to the Trash. Nothing is permanently deleted.")
                    .tone(\.textSecondary)
                if !plan.blockedGroups.isEmpty {
                    Label("\(Fmt.count(plan.blockedGroups.count, "group")) would lose every copy and will be skipped.",
                          systemImage: "exclamationmark.triangle.fill")
                        .tone(\.warn)
                }
            case .working:
                Text("Moving files to the Trash…")
                    .font(.system(size: 24, weight: .bold, design: .rounded))
            case .done:
                Text("Finished")
                    .font(.system(size: 24, weight: .bold, design: .rounded))
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(20)
    }

    // MARK: Review list

    private var reviewList: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 14) {
                ForEach(plan.groups) { group in
                    VStack(alignment: .leading, spacing: 8) {
                        HStack(spacing: 8) {
                            Text("Group \(group.number)").font(.headline)
                            KindBadge(kind: group.kind)
                        }
                        if let reason = group.blockedReason {
                            Label(reason + " This group will be skipped.",
                                  systemImage: "exclamationmark.triangle.fill")
                                .font(.callout)
                                .tone(\.warn)
                        }
                        ForEach(group.delete) { image in
                            ReviewRow(image: image, icon: "trash.fill", tint: \.delete,
                                      note: group.blockedReason == nil ? "Move to Trash" : "Skipped")
                        }
                        ForEach(group.keep) { image in
                            ReviewRow(image: image, icon: "checkmark.circle.fill", tint: \.keep, note: "Keep")
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .cardStyle(padding: 14)
                }
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 16)
        }
    }

    // MARK: Working / result

    private var workingView: some View {
        VStack(spacing: 14) {
            Spacer()
            ProgressView().controlSize(.large)
            Text("Please wait…").tone(\.textSecondary)
            Spacer()
        }
        .frame(maxWidth: .infinity)
    }

    private func resultView(_ report: DeletionReport) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                VStack(alignment: .leading, spacing: 6) {
                    Label("\(Fmt.count(report.trashed.count, "file")) moved to the Trash · \(Fmt.bytes(report.bytesFreed)) freed",
                          systemImage: "checkmark.circle.fill")
                        .tone(\.keep)
                        .font(.headline)
                    Text("You can put them back from the Trash in Finder if you change your mind.")
                        .font(.callout)
                        .tone(\.textSecondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .cardStyle(padding: 14)

                if !report.skipped.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Skipped for safety").font(.headline)
                        ForEach(Array(report.skipped.enumerated()), id: \.offset) { _, item in
                            ReviewRow(image: item.image, icon: "exclamationmark.triangle.fill",
                                      tint: \.warn, note: item.reason)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .cardStyle(padding: 14)
                }
                if !report.failed.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Could not be moved").font(.headline)
                        ForEach(Array(report.failed.enumerated()), id: \.offset) { _, item in
                            ReviewRow(image: item.image, icon: "xmark.octagon.fill",
                                      tint: \.delete, note: item.reason)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .cardStyle(padding: 14)
                }
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 16)
        }
    }

    // MARK: Footer

    @ViewBuilder
    private var footer: some View {
        HStack {
            switch model.deletionPhase {
            case .review:
                Button("Cancel") { model.dismissReview() }
                    .buttonStyle(SoftButtonStyle())
                    .keyboardShortcut(.cancelAction)
                Spacer()
                Button {
                    confirming = true
                } label: {
                    Label("Move \(Fmt.count(plan.filesToTrash.count, "File")) to Trash…", systemImage: "trash")
                }
                .buttonStyle(ProminentButtonStyle(tone: \.deleteTone))
                .disabled(plan.isEmpty)
            case .working:
                Spacer()
            case .done:
                Spacer()
                Button("Done") { model.dismissReview() }
                    .buttonStyle(ProminentButtonStyle())
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(16)
        .background(p.sidebar.gradient)
    }
}

private struct ReviewRow: View {
    @Environment(\.palette) private var p
    let image: ImageRecord
    let icon: String
    let tint: KeyPath<Palette, Color>
    let note: String

    var body: some View {
        HStack(spacing: 12) {
            ThumbnailView(url: image.url, maxPixel: 160, contentMode: .fill)
                .frame(width: 48, height: 48)
                .recessed(radius: 8)
            VStack(alignment: .leading, spacing: 2) {
                Text(image.fileName).lineLimit(1).truncationMode(.middle)
                Text(image.folderPath)
                    .font(.caption)
                    .tone(\.textSecondary)
                    .lineLimit(1)
                    .truncationMode(.head)
                Text("\(image.format) · \(image.dimensionsText) · \(Fmt.bytes(image.fileSize))")
                    .font(.caption)
                    .tone(\.textTertiary)
            }
            Spacer()
            Label(note, systemImage: icon)
                .font(.callout)
                .foregroundStyle(p[keyPath: tint])
                .lineLimit(2)
                .multilineTextAlignment(.trailing)
                .frame(maxWidth: 220, alignment: .trailing)
        }
        .padding(.vertical, 2)
    }
}
