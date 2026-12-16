import Foundation

// MARK: - Candidate pairs

/// A pair of images worth examining, with everything cheap we already know about it.
struct CandidatePair {
    let i: Int
    let j: Int
    var exact = false
    var hashIdentical = false
    /// Hashes close enough to verify on the pixels as a possible edit / crop.
    var editCandidate = false
    /// Hashes within the slider: a possible look-alike neighbouring shot.
    var neighborCandidate = false
    var name: NameLink?
    var sameMoment = false
    var measure: ImageMatcher.Measure?

    init(i: Int, j: Int) {
        self.i = i
        self.j = j
    }

    /// Exact copies and strictly identical pictures need no pixel check.
    var needsVerification: Bool { !(exact || hashIdentical) }
}

/// Step 1 of grouping: nominate pairs from four independent sources.
///   • identical bytes (SHA-256),
///   • close hashes (BK-tree, sub-quadratic),
///   • file names (IMG_E1234 ↔ IMG_1234 …),
///   • the same capture second (and camera).
/// Names and capture time find edits and crops that the hashes cannot.
enum CandidateFinder {
    static let maxCandidates = 60_000

    static func find(records: [ImageRecord],
                     thresholds t: MatchThresholds,
                     isCancelled: () -> Bool) -> (pairs: [CandidatePair], truncated: Bool) {
        var index: [UInt64: Int] = [:]
        var pairs: [CandidatePair] = []

        func upsert(_ x: Int, _ y: Int, _ update: (inout CandidatePair) -> Void) {
            let i = min(x, y), j = max(x, y)
            let key = (UInt64(i) << 32) | UInt64(j)
            if let existing = index[key] {
                update(&pairs[existing])
            } else {
                var pair = CandidatePair(i: i, j: j)
                update(&pair)
                index[key] = pairs.count
                pairs.append(pair)
            }
        }

        // 1. Byte-identical files: a star around the first file of each group.
        var bySHA: [String: [Int]] = [:]
        for (n, record) in records.enumerated() {
            if let sha = record.sha256 { bySHA[sha, default: []].append(n) }
        }
        var representatives: [Int] = []
        var seenSHA = Set<String>()
        for (n, record) in records.enumerated() {
            if let sha = record.sha256 {
                if seenSHA.insert(sha).inserted { representatives.append(n) }
            } else {
                representatives.append(n)
            }
        }
        for (_, members) in bySHA where members.count > 1 {
            let sorted = members.sorted { records[$0].id < records[$1].id }
            for other in sorted.dropFirst() { upsert(sorted[0], other) { $0.exact = true } }
        }

        // 2. Hash candidates among one representative per distinct file content.
        var tree = BKTree()
        for (slot, n) in representatives.enumerated() {
            tree.insert(hash: records[n].fingerprint.pHash, item: slot)
        }
        for (slot, n) in representatives.enumerated() {
            if isCancelled() { break }
            for other in tree.query(hash: records[n].fingerprint.pHash, radius: t.queryRadius) where other > slot {
                let m = representatives[other]
                let measure = ImageMatcher.measure(records[n], records[m])
                let identical = ImageMatcher.isVisuallyIdentical(measure, t)
                let edit = ImageMatcher.isEditCandidate(measure, t)
                let neighbor = t.includeSimilar && ImageMatcher.isNeighborCandidate(measure, t)
                guard identical || edit || neighbor else { continue }
                upsert(n, m) {
                    $0.hashIdentical = identical
                    $0.editCandidate = edit
                    $0.neighborCandidate = neighbor
                    $0.measure = measure
                }
            }
        }

        // 3. File names.
        var byStem: [String: [Int]] = [:]
        for (n, record) in records.enumerated() {
            let stem = NameMatcher.key(for: record.fileName).stem
            if !stem.isEmpty { byStem[stem, default: []].append(n) }
        }
        for (_, members) in byStem where members.count > 1 {
            if isCancelled() { break }
            let list = Array(members.prefix(12))
            for x in 0..<list.count {
                for y in (x + 1)..<list.count {
                    if let link = NameMatcher.link(records[list[x]], records[list[y]]) {
                        upsert(list[x], list[y]) { $0.name = link }
                    }
                }
            }
        }

        // 4. Same capture second (and same camera when both are known).
        var byMoment: [Int64: [Int]] = [:]
        for (n, record) in records.enumerated() {
            if let time = record.captureTime {
                byMoment[Int64(time.timeIntervalSince1970.rounded(.down)), default: []].append(n)
            }
        }
        for (_, members) in byMoment where members.count > 1 && members.count <= 8 {
            for x in 0..<members.count {
                for y in (x + 1)..<members.count {
                    let a = records[members[x]], b = records[members[y]]
                    if let ca = a.cameraModel, let cb = b.cameraModel, ca != cb { continue }
                    upsert(members[x], members[y]) { $0.sameMoment = true }
                }
            }
        }

        // Safety valve for gigantic libraries: keep the most promising pairs.
        var truncated = false
        if pairs.count > maxCandidates {
            truncated = true
            func priority(_ p: CandidatePair) -> Double {
                if p.exact { return 1000 }
                if p.hashIdentical { return 900 }
                if p.name?.strength == .strong { return 800 }
                if p.sameMoment { return 600 }
                return 100 - (p.measure?.averageDistance ?? 50)
            }
            pairs.sort { priority($0) > priority($1) }
            pairs = Array(pairs.prefix(maxCandidates))
        }
        return (pairs, truncated)
    }
}

// MARK: - Links

/// Step 3: turn candidate pairs (plus the pixel verification results) into links.
///
/// Names and pixels are independent witnesses and either one can link two photos:
///   • strong name link (IMG_E1234 ↔ IMG_1234 in one folder)     → linked, even if the pixels differ
///     (flagged "name only" when the pictures could not be matched);
///   • pixels agree (residual ≤ sameShot)                         → linked as the same photo;
///   • weaker pixel match + hashes close + slider allows           → linked as a similar shot.
/// A pair that fails every test is never linked, which is why raising the number of candidates
/// (a low slider) can no longer produce unrelated groups.
enum LinkBuilder {
    static func build(records: [ImageRecord],
                      pairs: [CandidatePair],
                      residuals: [Int: Double],
                      thresholds t: MatchThresholds) -> [MemberLink] {
        var links: [MemberLink] = []
        for (n, pair) in pairs.enumerated() {
            let a = records[pair.i], b = records[pair.j]
            let measure = pair.measure ?? ImageMatcher.measure(a, b)
            let hashSimilarity = ImageMatcher.hashSimilarity(measure)
            let residual = residuals[n]

            var evidence = Set<Evidence>()
            var kind: MatchKind?
            var similarity = hashSimilarity
            var note: String?
            var editedID: String?
            var nameOnly = false
            if pair.sameMoment { evidence.insert(.time) }

            if pair.exact {
                kind = .exactDuplicate
                evidence.insert(.bytes)
                similarity = 100
            } else if pair.hashIdentical {
                kind = .visuallyIdentical
                evidence.insert(.visual)
            } else {
                let sameShot = residual.map { $0 <= t.sameShotMaxResidual } ?? false
                let neighbor = residual.map { $0 <= t.neighborMaxResidual } ?? false
                if let residual { similarity = max(hashSimilarity, ImageMatcher.residualSimilarity(residual)) }

                if let name = pair.name {
                    evidence.insert(.name)
                    note = name.reason
                    editedID = name.editedID
                    if name.strength == .strong {
                        kind = .editedVersion
                        if neighbor { evidence.insert(.visual) } else { nameOnly = true }
                    } else if sameShot {
                        kind = .editedVersion
                        evidence.insert(.visual)
                    } else if neighbor && t.includeSimilar {
                        kind = .similar
                        evidence.insert(.visual)
                    }
                }
                if kind == nil {
                    if sameShot && (pair.editCandidate || pair.sameMoment || pair.neighborCandidate) {
                        kind = .editedVersion
                        evidence.insert(.visual)
                    } else if neighbor && t.includeSimilar && pair.neighborCandidate {
                        kind = .similar
                        evidence.insert(.visual)
                    }
                }
            }
            guard let kind else { continue }
            links.append(MemberLink(a: a.id, b: b.id, kind: kind,
                                    similarity: kind == .exactDuplicate ? 100 : min(similarity, 99.9),
                                    evidence: evidence, note: note, editedID: editedID,
                                    nameOnly: nameOnly))
        }
        return links
    }
}

// MARK: - Groups

/// Step 4: connected components of the link graph become groups.
///
/// Linking is *transitive* on purpose (A≈B and B≈C put all three together): a photo and its edits,
/// its re-saves and its neighbours form one family. Chain-merging of unrelated photos is
/// prevented upstream, because every single link must pass the pixel verification.
public enum DuplicateGrouper {

    static func build(records: [ImageRecord],
                      links: [MemberLink],
                      requireBothFolders: Bool) -> [DuplicateGroup] {
        var position: [String: Int] = [:]
        for (n, record) in records.enumerated() { position[record.id] = n }

        var parent = Array(0..<records.count)
        func find(_ x: Int) -> Int {
            var root = x
            while parent[root] != root { root = parent[root] }
            var cursor = x
            while parent[cursor] != root { let next = parent[cursor]; parent[cursor] = root; cursor = next }
            return root
        }
        for link in links {
            guard let a = position[link.a], let b = position[link.b] else { continue }
            parent[find(a)] = find(b)
        }

        var members: [Int: [Int]] = [:]
        for n in 0..<records.count { members[find(n), default: []].append(n) }
        var linksByRoot: [Int: [MemberLink]] = [:]
        for link in links {
            if let a = position[link.a] { linksByRoot[find(a), default: []].append(link) }
        }

        var groups: [DuplicateGroup] = []
        for (root, indices) in members where indices.count >= 2 {
            let groupRecords = indices.map { records[$0] }
            if requireBothFolders {
                let roles = Set(groupRecords.map { $0.role })
                guard roles.contains(.folderA) && roles.contains(.folderB) else { continue }
            }
            groups.append(makeGroup(records: groupRecords, links: linksByRoot[root] ?? [], id: UUID()))
        }
        // Most certain groups first, then the ones that free the most space.
        return groups.sorted {
            if $0.kind != $1.kind { return $0.kind < $1.kind }
            return $0.redundantBytes > $1.redundantBytes
        }
    }

    /// After some files were trashed: drop them, re-link byte-identical survivors, and re-split
    /// the rest (a group whose bridge photo was deleted may fall apart into two groups).
    /// The largest surviving group keeps the old id so decisions and open previews stay attached.
    public static func rebuild(group: DuplicateGroup,
                               removing removed: Set<String>,
                               requireBothFolders: Bool) -> [DuplicateGroup] {
        let remaining = group.members.filter { !removed.contains($0.id) }.map { $0.image }
        guard remaining.count >= 2 else { return [] }
        let ids = Set(remaining.map { $0.id })
        var links = group.links.filter { ids.contains($0.a) && ids.contains($0.b) }

        var bySHA: [String: [ImageRecord]] = [:]
        for record in remaining {
            if let sha = record.sha256 { bySHA[sha, default: []].append(record) }
        }
        for (_, same) in bySHA where same.count > 1 {
            let sorted = same.sorted { $0.id < $1.id }
            for other in sorted.dropFirst() {
                links.append(MemberLink(a: sorted[0].id, b: other.id, kind: .exactDuplicate, similarity: 100,
                                        evidence: [.bytes], note: nil, editedID: nil, nameOnly: false))
            }
        }

        let rebuilt = build(records: remaining, links: links, requireBothFolders: requireBothFolders)
        guard let biggest = rebuilt.indices.max(by: { rebuilt[$0].members.count < rebuilt[$1].members.count }) else {
            return []
        }
        var result = rebuilt
        let g = rebuilt[biggest]
        result[biggest] = DuplicateGroup(id: group.id, members: g.members, kind: g.kind,
                                         suggestionReason: g.suggestionReason, links: g.links, shots: g.shots)
        return result
    }

    static func makeGroup(records: [ImageRecord], links: [MemberLink], id: UUID) -> DuplicateGroup {
        let sorted = QualityRanker.sorted(records)
        let reference = sorted[0]
        let byID = Dictionary(uniqueKeysWithValues: sorted.map { ($0.id, $0) })
        let order = Dictionary(uniqueKeysWithValues: sorted.enumerated().map { ($0.element.id, $0.offset) })

        // Strongest route from the reference to every member. The "loosest" kind along the
        // route is the member's kind, so a copy of a copy of the reference stays "exact".
        struct Route {
            var kind: MatchKind
            var parent: String?
            var link: MemberLink?
        }
        var routes: [String: Route] = [reference.id: Route(kind: .exactDuplicate, parent: nil, link: nil)]
        let ordered = links.sorted {
            if $0.kind != $1.kind { return $0.kind < $1.kind }
            return $0.similarity > $1.similarity
        }
        var changed = true
        var rounds = 0
        while changed && rounds <= sorted.count {
            changed = false
            rounds += 1
            for link in ordered {
                for (from, to) in [(link.a, link.b), (link.b, link.a)] {
                    guard to != reference.id, let source = routes[from] else { continue }
                    let kind = max(source.kind, link.kind)
                    if let current = routes[to], kind >= current.kind { continue }
                    routes[to] = Route(kind: kind, parent: from, link: link)
                    changed = true
                }
            }
        }

        func role(of id: String) -> VersionRole? {
            var edited = false, original = false
            for link in links where link.touches(id) {
                guard let editedID = link.editedID else { continue }
                if editedID == id { edited = true } else { original = true }
            }
            return edited ? .edited : (original ? .original : nil)
        }

        var members: [GroupMember] = []
        var firstWithSHA: [String: String] = [:]
        if let sha = reference.sha256 { firstWithSHA[sha] = reference.id }
        var loosest = MatchKind.exactDuplicate

        for image in sorted {
            if image.id == reference.id {
                members.append(GroupMember(image: image, kind: .exactDuplicate, similarity: 100,
                                           isReference: true, exactCopyOfID: nil,
                                           relation: "Reference: highest quality in this group",
                                           evidence: [], role: role(of: image.id), nameOnly: false))
                continue
            }
            var copyOf: String?
            if let sha = image.sha256 {
                if let first = firstWithSHA[sha] {
                    if first != reference.id { copyOf = first }
                } else {
                    firstWithSHA[sha] = image.id
                }
            }
            let route = routes[image.id]
            let link = route?.link
            let kind = route?.kind ?? .similar
            loosest = max(loosest, kind)
            let parentName = route?.parent.flatMap { byID[$0]?.fileName } ?? reference.fileName

            let relation: String
            switch link?.kind {
            case .exactDuplicate?: relation = "Exact copy of \(parentName)"
            case .visuallyIdentical?: relation = "Same picture as \(parentName), saved differently"
            case .editedVersion?: relation = link?.note ?? "Edited, cropped or re-exported version of \(parentName)"
            default: relation = "Similar shot to \(parentName)"
            }
            members.append(GroupMember(image: image, kind: kind, similarity: link?.similarity ?? 0,
                                       isReference: false, exactCopyOfID: copyOf,
                                       relation: relation,
                                       evidence: Evidence.allCases.filter { link?.evidence.contains($0) == true },
                                       role: role(of: image.id), nameOnly: link?.nameOnly ?? false))
        }

        // Shots: images that are the same photograph (every link except "similar shot").
        var shotParent = Array(0..<sorted.count)
        func shotFind(_ x: Int) -> Int {
            var root = x
            while shotParent[root] != root { root = shotParent[root] }
            return root
        }
        for link in links where link.kind <= .editedVersion {
            if let a = order[link.a], let b = order[link.b] { shotParent[shotFind(a)] = shotFind(b) }
        }
        var shotMembers: [Int: [Int]] = [:]
        for n in 0..<sorted.count { shotMembers[shotFind(n), default: []].append(n) }
        let shots = shotMembers.values
            .map { $0.sorted() }
            .sorted { $0[0] < $1[0] }
            .map { $0.map { sorted[$0].id } }

        return DuplicateGroup(id: id, members: members, kind: loosest,
                              suggestionReason: QualityRanker.reason(sorted: sorted),
                              links: links, shots: shots)
    }
}
