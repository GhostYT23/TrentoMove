import Foundation
@main struct Check {
    static func main() throws {
        let f = try GTFSImporter.load(directory:URL(fileURLWithPath:ProcessInfo.processInfo.environment["TRENTO_GTFS_DIR"]!))
        let stops = f.stops.values.sorted { $0.id < $1.id }
        var transfers = [String:WalkPath]()
        func path(_ a:Place, _ b:Place) -> WalkPath {
            let d = a.coordinate.distance(to:b.coordinate)
            return WalkPath(from:a,to:b,seconds:Int(ceil(d/1.3)),meters:d)
        }
        for a in stops {
            for b in stops where a.id != b.id && a.coordinate.distance(to:b.coordinate) <= 220 {
                let p = path(a.place,b.place); transfers[p.id] = p
            }
        }
        for r in f.transfers where r.from != r.to {
            let p = path(f.stops[r.from]!.place,f.stops[r.to]!.place)
            transfers[p.id] = r.type == 3 ? nil : p
        }
        let edges = Array(transfers.values)
        var same = 0, nonempty = 0
        for i in 0..<42 {
            let a = stops[(i*197+19)%stops.count], b = stops[(i*241+89)%stops.count]
            let access = [path(a.place,a.place)], egress = [path(b.place,b.place)]
            let date = f.clock.anchor(f.clock.day(["20261027","20261225","20261025","20270328","20260910","20270608","20261104"][i%7])!).addingTimeInterval(Double((i*73+403)%1440)*60)
            let q = RoutingRequest(date:date,mode:i%2==0 ? .depart : .now,maxChanges:i%3)
            let old = try LegacyRouter(feed:f).route(q,access:access,egress:egress,transfers:edges)
            let new = try TransitRouter(feed:f).route(q,access:access,egress:egress,transfers:edges)
            if !old.isEmpty { nonempty += 1 }
            if old == new { same += 1 }
            print(i, a.id, b.id, old.count, new.count, old==new)
            if old != new { print(old.map(\.id),new.map(\.id)) }
        }
        print("42 cases",same,"equal",nonempty,"non-empty")
    }
}
