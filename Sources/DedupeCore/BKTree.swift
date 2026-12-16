import Foundation

/// A BK-tree indexes items by a metric (here: Hamming distance between 64-bit hashes), so a
/// "find everything within distance r" query only visits a small part of the tree instead of
/// comparing against every image. This keeps grouping fast for libraries with many thousands
/// of photos.
struct BKTree {
    private struct Node {
        let hash: UInt64
        var items: [Int]                 // all items that have exactly this hash
        var children: [Int: Int]         // distance → index of child node
    }

    private var nodes: [Node] = []

    var isEmpty: Bool { nodes.isEmpty }

    mutating func insert(hash: UInt64, item: Int) {
        if nodes.isEmpty {
            nodes.append(Node(hash: hash, items: [item], children: [:]))
            return
        }
        var current = 0
        while true {
            let distance = (nodes[current].hash ^ hash).nonzeroBitCount
            if distance == 0 {
                nodes[current].items.append(item)
                return
            }
            if let child = nodes[current].children[distance] {
                current = child
            } else {
                let newIndex = nodes.count
                nodes.append(Node(hash: hash, items: [item], children: [:]))
                nodes[current].children[distance] = newIndex
                return
            }
        }
    }

    /// All items whose hash is within `radius` bits of `hash` (including exact matches).
    func query(hash: UInt64, radius: Int) -> [Int] {
        guard !nodes.isEmpty else { return [] }
        var result: [Int] = []
        var stack = [0]
        while let index = stack.popLast() {
            let node = nodes[index]
            let distance = (node.hash ^ hash).nonzeroBitCount
            if distance <= radius { result.append(contentsOf: node.items) }
            // Triangle inequality: only children whose edge label is within
            // [distance − radius, distance + radius] can contain matches.
            let low = max(0, distance - radius)
            let high = distance + radius
            for (edge, child) in node.children where edge >= low && edge <= high {
                stack.append(child)
            }
        }
        return result
    }
}
