import SwiftUI
import AppKit
import DedupeCore

// MARK: - Group

struct GroupCardView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.palette) private var p
    let number: Int
    let group: DuplicateGroup
    /// Photos per row. More photos than this wrap onto the next row.
    let columns: Int

    private var gridColumns: [GridItem] {
        Array(repeating: GridItem(.flexible(), spacing: 16, alignment: .top), count: max(1, columns))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            header

            if group.shots.count > 1 {
                // Several shots (a photo and its edits, plus neighbouring frames): one section each.
                ForEach(Array(group.shots.enumerated()), id: \.offset) { index, ids in
                    VStack(alignment: .leading, spacing: 10) {
                        HStack(spacing: 8) {
                            Text("Shot \(index + 1)")
                                .font(.subheadline.weight(.semibold))
                            Text("\(Fmt.count(ids.count, "version"))")
                                .font(.caption)
                                .tone(\.textSecondary)
                        }
                        grid(for: ids)
                    }
                    .padding(12)
                    .background(
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .fill(p.inset.top.opacity(p.isDark ? 0.45 : 0.30))
                    )
                }
            } else {
                grid(for: group.members.map { $0.id })
            }
        }
        .padding(18)
        .elevated(\.level1, radius: 20, depth: .mid)
    }

    private func grid(for ids: [String]) -> some View {
        LazyVGrid(columns: gridColumns, alignment: .leading, spacing: 16) {
            ForEach(ids, id: \.self) { id in
                if let member = group.member(withID: id) {
                    ImageCardView(group: group, member: member, columns: columns)
                }
            }
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 10) {
                Text("Group \(number)").font(.title3.weight(.bold))
                KindBadge(kind: group.kind)
                Text("\(Fmt.count(group.members.count, "image")) · \(Fmt.bytes(group.redundantBytes)) redundant")
                    .font(.callout)
                    .tone(\.textSecondary)
                Spacer()
                Button {
                    if group.members.count > 1 {
                        model.showComparison(group.reference.id, group.members[1].id, in: group)
                    }
                } label: {
                    Label("Compare…", systemImage: "square.split.2x1")
                }
                .buttonStyle(SoftButtonStyle())

                if group.needsHumanChoice {
                    if group.hasOriginalAndEditedRoles {
                        Button { model.keepOriginals(in: group) } label: {
                            Label("Keep Originals", systemImage: "photo")
                        }
                        .buttonStyle(SoftButtonStyle())
                        .help("Keep the originals (e.g. IMG_1234) and mark their edited versions (IMG_E1234) for deletion.")

                        Button { model.keepEdited(in: group) } label: {
                            Label("Keep Edited", systemImage: "slider.horizontal.3")
                        }
                        .buttonStyle(SoftButtonStyle())
                        .help("Keep the edited versions and mark the originals for deletion.")
                    }
                    Button { model.applySuggestion(to: group) } label: {
                        Label("Keep Highest Quality", systemImage: "star")
                    }
                    .buttonStyle(SoftButtonStyle())
                    .help("Keep only the highest-quality image and mark every other image for deletion. Nothing is deleted until you confirm.")
                } else {
                    Button { model.applySuggestion(to: group) } label: {
                        Label("Use Suggestion", systemImage: "wand.and.stars")
                    }
                    .buttonStyle(SoftButtonStyle())
                    .help("Keep the suggested image and mark the others for deletion. Nothing is deleted until you confirm.")
                }
            }

            HStack(spacing: 6) {
                Image(systemName: "star.fill").foregroundStyle(p.keep).font(.caption)
                Text(group.needsHumanChoice
                     ? "Highest quality: **\(group.reference.image.fileName)** — \(group.suggestionReason)"
                     : "Suggested keeper: **\(group.reference.image.fileName)** — \(group.suggestionReason)")
                    .font(.caption)
                    .tone(\.textSecondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            switch group.kind {
            case .editedVersion:
                Text("Versions of the same photo (edited, cropped or re-saved). There is no automatic suggestion: whether you keep the original or the edit is up to you.")
                    .font(.caption)
                    .tone(\.violet)
            case .similar:
                Text("Includes look-alike neighbouring shots. Compare them before deciding – bulk suggestions skip this group.")
                    .font(.caption)
                    .tone(\.warn)
            default:
                EmptyView()
            }
        }
    }
}

// MARK: - Image card

struct ImageCardView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.palette) private var p
    let group: DuplicateGroup
    let member: GroupMember
    let columns: Int

    /// Bigger cards get a sharper thumbnail.
    private var thumbnailPixels: Int {
        if columns <= 2 { return 1400 }
        if columns == 3 { return 800 }
        return 560
    }

    var body: some View {
        let image = member.image
        let decision = model.decision(for: member.id)
        let reference = group.reference.image
        let outline: Color? = (decision == .keep) ? p.keep : ((decision == .delete) ? p.delete : nil)

        VStack(alignment: .leading, spacing: 10) {
            thumbnail(image: image, decision: decision)

            Text(image.fileName)
                .font(.subheadline.weight(.semibold))
                .lineLimit(3)
                .truncationMode(.middle)
                .textSelection(.enabled)

            classification

            Grid(alignment: .topLeading, horizontalSpacing: 8, verticalSpacing: 4) {
                row("Format", image.format)
                row("Dimensions", image.dimensionsText)
                GridRow {
                    label("Size")
                    HStack(spacing: 6) {
                        Text(Fmt.bytes(image.fileSize)).fontWeight(.medium)
                        if !member.isReference {
                            Text("\(Fmt.signedBytes(image.fileSize - reference.fileSize)) vs reference")
                                .tone(\.textSecondary)
                        }
                    }
                    .font(.caption)
                    .help("\(image.fileSize.formatted()) bytes")
                }
                row("Modified", Fmt.date(image.modified))
                GridRow {
                    label("Location")
                    VStack(alignment: .leading, spacing: 1) {
                        if image.role != .single {
                            Text(image.role.displayName)
                                .fontWeight(.semibold)
                                .foregroundStyle(image.role == .folderA ? p.info : p.violet)
                        }
                        Text(image.folderPath)
                            .lineLimit(3)
                            .truncationMode(.head)
                            .textSelection(.enabled)
                    }
                    .font(.caption)
                }
            }

            Spacer(minLength: 0)

            HStack(spacing: 8) {
                Button { model.toggle(.keep, for: member, in: group) } label: {
                    Label("Keep", systemImage: decision == .keep ? "checkmark.circle.fill" : "checkmark.circle")
                }
                .buttonStyle(DecisionButtonStyle(active: decision == .keep, kind: .keep))
                .help("Keep this image")

                Button { model.toggle(.delete, for: member, in: group) } label: {
                    Label("Delete", systemImage: decision == .delete ? "trash.fill" : "trash")
                }
                .buttonStyle(DecisionButtonStyle(active: decision == .delete, kind: .delete))
                .help("Mark for deletion (moved to the Trash only after you confirm)")

                actionsMenu
            }
        }
        .padding(12)
        .elevated(\.level2, radius: 15, depth: .low, lifts: true)
        .overlay {
            if let outline {
                RoundedRectangle(cornerRadius: 15, style: .continuous)
                    .strokeBorder(outline, lineWidth: 2)
            }
        }
    }

    // MARK: Pieces

    private func thumbnail(image: ImageRecord, decision: Decision?) -> some View {
        Color.clear
            .aspectRatio(4.0 / 3.0, contentMode: .fit)
            .overlay(
                ThumbnailView(url: image.url, maxPixel: thumbnailPixels)
                    .padding(6)
                    .opacity(decision == .delete ? 0.5 : 1)
            )
            .recessed(radius: 11)
            .overlay { decisionOverlay(decision).allowsHitTesting(false) }
            .overlay(alignment: .topLeading) {
                if image.role != .single {
                    Badge(text: image.role.displayName,
                          color: image.role == .folderA ? p.info : p.violet)
                        .background(.regularMaterial, in: Capsule())
                        .padding(7)
                }
            }
            .overlay(alignment: .topTrailing) {
                if member.isReference {
                    Badge(text: group.needsHumanChoice ? "Highest quality" : "Suggested",
                          color: p.keep, systemImage: "star.fill")
                        .background(.regularMaterial, in: Capsule())
                        .padding(7)
                }
            }
            .contentShape(Rectangle())
            .onTapGesture { model.showPreview(of: member.id, in: group) }
            .help("Click to preview and zoom")
    }

    @ViewBuilder
    private func decisionOverlay(_ decision: Decision?) -> some View {
        switch decision {
        case .delete:
            ZStack {
                p.delete.opacity(0.14)
                Image(systemName: "trash.fill").font(.system(size: 34)).foregroundStyle(p.delete)
            }
        case .keep:
            VStack {
                Spacer()
                HStack {
                    Spacer()
                    Image(systemName: "checkmark.seal.fill")
                        .font(.title)
                        .foregroundStyle(p.keep)
                        .padding(8)
                }
            }
        case .none:
            EmptyView()
        }
    }

    /// Kind, similarity, why it is in the group (relation + evidence) and original/edited role.
    @ViewBuilder
    private var classification: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 6) {
                if member.isReference {
                    Badge(text: group.needsHumanChoice ? "Highest quality" : "Reference · best quality",
                          color: p.keep, systemImage: "star.fill")
                } else {
                    KindBadge(kind: member.kind)
                    Badge(text: "\(Fmt.percent(member.similarity)) match")
                        .help("How closely this image matches the one it is linked to (names count as evidence too).")
                }
                if let role = member.role {
                    Badge(text: role == .original ? "Original" : "Edited",
                          color: role == .original ? p.info : p.violet)
                }
            }

            if !member.isReference {
                Text(member.relation)
                    .font(.caption)
                    .tone(\.textSecondary)
                    .lineLimit(3)
                    .fixedSize(horizontal: false, vertical: true)
                if !member.evidence.isEmpty {
                    HStack(spacing: 4) {
                        ForEach(member.evidence, id: \.self) { evidence in
                            Badge(text: evidence.rawValue, color: p.accent, systemImage: "checkmark")
                                .help(evidenceHelp(evidence))
                        }
                    }
                }
                if member.nameOnly {
                    Badge(text: "Name match only: check", color: p.warn, systemImage: "exclamationmark.triangle.fill")
                        .help("The file names say this is the same photo, but the pictures could not be matched. Compare them before deleting.")
                }
            }

            if let otherID = member.exactCopyOfID, let other = group.member(withID: otherID) {
                Text("Exact copy of \(other.image.fileName)")
                    .font(.caption)
                    .tone(\.keep)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
        }
    }

    private func evidenceHelp(_ evidence: Evidence) -> String {
        switch evidence {
        case .bytes: return "The files are byte-for-byte identical."
        case .visual: return "The pictures match (checked on the pixels, allowing for crops and edits)."
        case .name: return "The file names point to the same photo (for example IMG_E1234 and IMG_1234)."
        case .time: return "Both were taken at the same moment (capture time in the metadata)."
        }
    }

    private var actionsMenu: some View {
        Menu {
            Button("Preview…") { model.showPreview(of: member.id, in: group) }
            if !member.isReference {
                Button("Compare with Reference…") {
                    model.showComparison(group.reference.id, member.id, in: group)
                }
            }
            Divider()
            Button("Reveal in Finder") {
                NSWorkspace.shared.activateFileViewerSelecting([member.image.url])
            }
            Button("Open in Default App") { NSWorkspace.shared.open(member.image.url) }
            Button("Copy Path") {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(member.image.url.path, forType: .string)
            }
            Divider()
            Button("Keep This, Delete the Others") { model.keepOnly(member, in: group) }
            Button("Clear Decision") { model.setDecision(nil, for: member.id, in: group) }
                .disabled(model.decision(for: member.id) == nil)
        } label: {
            Image(systemName: "ellipsis.circle").font(.title3)
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
    }

    private func label(_ text: String) -> some View {
        Text(text)
            .font(.caption)
            .tone(\.textSecondary)
            .gridColumnAlignment(.trailing)
    }

    private func row(_ title: String, _ value: String) -> some View {
        GridRow {
            label(title)
            Text(value).font(.caption)
        }
    }
}
