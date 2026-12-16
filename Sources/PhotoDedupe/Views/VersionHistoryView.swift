import SwiftUI

struct VersionHistoryView: View {
    @Environment(\.palette) private var p

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                HStack(spacing: 18) {
                    LogoView(size: 64)
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Version History")
                            .font(.system(size: 30, weight: .bold, design: .rounded))
                        Text("Photo Dedupe \(AppInfo.version) (build \(AppInfo.build))")
                            .font(.title3)
                            .tone(\.textSecondary)
                    }
                    Spacer()
                }

                ForEach(AppInfo.releases) { release in
                    ReleaseCard(release: release, isCurrent: release.version == AppInfo.version)
                }

                Text("The 1.1 design follows the “layered depth” approach: several shades of one colour stacked from dark to light, a soft light edge, and shadows of different sizes.")
                    .font(.caption)
                    .tone(\.textTertiary)
            }
            .padding(28)
            .frame(maxWidth: 860, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
        .navigationTitle("Version History")
    }
}

private struct ReleaseCard: View {
    @Environment(\.palette) private var p
    let release: Release
    let isCurrent: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 10) {
                Text("Version \(release.version)")
                    .font(.title2.weight(.bold))
                if isCurrent {
                    Badge(text: "Installed", color: p.keep, systemImage: "checkmark.circle.fill")
                }
                Spacer()
                Text(release.date).font(.callout).tone(\.textSecondary)
            }
            Text(release.title)
                .font(.headline)
                .tone(\.accent)

            VStack(alignment: .leading, spacing: 10) {
                ForEach(release.changes) { change in
                    HStack(alignment: .top, spacing: 10) {
                        Badge(text: change.kind.title, color: change.kind.color(p))
                            .frame(width: 86, alignment: .leading)
                        Text(change.text)
                            .font(.callout)
                            .fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: 0)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .cardStyle(padding: 20)
    }
}
