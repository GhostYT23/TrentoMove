import Foundation

public struct RailPoint: Equatable, Sendable {
    public let x: Double
    public let y: Double
    public init(_ x: Double, _ y: Double) { self.x = x; self.y = y }
}

/// One continuous polyline through the real node centres, including endpoint bends.
public enum TransitRail {
    public static func path(nodes: [RailPoint], spineX: Double = 32) -> [RailPoint] {
        guard let first = nodes.first, nodes.count > 1, let last = nodes.last else { return nodes }
        var points = [first]
        if first.x != spineX {
            points.append(RailPoint(spineX, first.y + min(20, (nodes[1].y - first.y) / 3)))
        }
        points.append(contentsOf: nodes.dropFirst().dropLast())
        if last.x != spineX {
            points.append(RailPoint(spineX, last.y - min(20, (last.y - nodes[nodes.count-2].y) / 3)))
        }
        points.append(last)
        return points
    }
    /// The marker represents the reported segment; it is not a geographic interpolation.
    public static func marker(nodes: [RailPoint], targetIndex: Int, stopped: Bool, fraction: Double? = nil) -> RailPoint? {
        guard nodes.indices.contains(targetIndex) else { return nil }
        if stopped { return nodes[targetIndex] }
        guard targetIndex > 0 else { return RailPoint(nodes[0].x, nodes[0].y - 18) }
        let polyline = path(nodes: nodes)
        guard let from = polyline.firstIndex(of: nodes[targetIndex-1]),
              let to = polyline.firstIndex(of: nodes[targetIndex]), from < to else { return nil }
        let segment = Array(polyline[from...to])
        let lengths = zip(segment, segment.dropFirst()).map { hypot($1.x-$0.x, $1.y-$0.y) }
        let progress = min(1, max(0, fraction ?? 0.5))
        var distance = lengths.reduce(0,+) * progress
        for index in lengths.indices {
            let length = lengths[index]
            if distance <= length, length > 0 {
                let t = distance / length
                return RailPoint(segment[index].x + (segment[index+1].x-segment[index].x)*t,
                                 segment[index].y + (segment[index+1].y-segment[index].y)*t)
            }
            distance -= length
        }
        return nodes[targetIndex]
    }
}
