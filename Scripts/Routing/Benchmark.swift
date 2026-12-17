import Foundation
import TransitCore

struct Case {
    var name: String, origin: String, destination: String, day: String
    var seconds: Int, mode: SearchMode, changes: Int, exact: Bool
    init(_ n: String,_ a: String,_ b: String,_ s: Int,_ m: SearchMode = .depart,_ c: Int = 2,_ e: Bool = false,_ d: String = "20261027") {
        name=n; origin=a; destination=b; seconds=s; mode=m; changes=c; exact=e; day=d
    }
}
actor Counts {
    var passes = 0, calls = 0
    func status(_ s:String) { if s.hasPrefix("Confronto") { passes += 1 } }
    func call() { calls += 1 }
}
@main struct Bench {
    static func main() async throws {
        let env = ProcessInfo.processInfo.environment
        let delay = UInt64(env["DELAY_MS"] ?? "0")! * 1_000_000
        let feed = try GTFSImporter.load(directory: URL(fileURLWithPath:env["TRENTO_GTFS_DIR"]!))
        let cases = [
            Case("Dante","247","2683",28800),
            Case("NordSud","54","119",27000),
            Case("Esatte","197","484",61200,.depart,2,true),
            Case("Festivo","344","54",45000,.depart,2,false,"20261101"),
            Case("Diretto","247","2683",28800,.depart,0),
            Case("Arrivo","247","2683",32400,.arrive,0),
            Case("Ultimo","54","119",86399,.last,1,true),
            Case("Stress","247","2683",32400,.arrive,2)
        ]
        @Sendable func path(_ a:Place,_ b:Place,_ verified:Bool = false) -> WalkPath {
            let d = a.coordinate.distance(to:b.coordinate)
            if a.stopID != nil && a.stopID == b.stopID { return WalkPath(from:a,to:b,seconds:0,meters:0) }
            return WalkPath(from:a,to:b,seconds:verified ? Int(ceil(d*1.22/1.3)) : Int(floor(d/2)), meters:verified ? d*1.22 : d,verified:verified)
        }
        var transfers = [String:WalkPath]()
        for a in feed.stops.values {
            for b in feed.stops.values where a.id != b.id && a.coordinate.distance(to:b.coordinate) <= 220 {
                let p = path(a.place,b.place); transfers[p.id] = p
            }
        }
        for r in feed.transfers where r.from != r.to {
            let p = path(feed.stops[r.from]!.place,feed.stops[r.to]!.place)
            transfers[p.id] = r.type == 3 ? nil : p
        }
        let edges = Array(transfers.values)
        print("case,kind,run,ms,results,passes,calls,digest,metrics")
        for c in cases where (env["CASES"]?.split(separator:",").contains(Substring(c.name)) ?? (c.name != "Stress")) {
            func place(_ id:String) -> Place {
                var p = feed.stops[id]!.place
                if !c.exact { p.stopID = nil; p.id = "location-" + id }
                return p
            }
            let a = place(c.origin), b = place(c.destination)
            let access = CandidateStops.nearby(in:feed,place:a).map {path(a,$0.place)}
            let egress = CandidateStops.nearby(in:feed,place:b).map {path($0.place,b)}
            let date = feed.clock.anchor(feed.clock.day(c.day)!).addingTimeInterval(Double(c.seconds))
            let q = RoutingRequest(date:date,mode:c.mode,maxChanges:c.changes)
            let planner = VerifiedJourneyPlanner()
            for kind in (env["KINDS"] ?? "route,plan").split(separator:",") {
                for run in Int(env["FIRST"] ?? "0")!...Int(env["RUNS"] ?? "3")! {
                    var fresh = feed
                    if kind == "cold" { fresh.trips = feed.trips }
                    let known = kind == "known" ? (access + egress).map { path($0.from,$0.to,true) } : []
                    let counts = Counts()
                    let start = DispatchTime.now().uptimeNanoseconds
                    var result:[Journey] = [], errorName = ""
                    do {
                        if kind == "route" {
                            result = try TransitRouter(feed:feed).route(q, access:access,egress:egress,transfers:edges)
                        } else {
                            result = try await planner.plan(feed:fresh,from:a,to:b,request:q,knownPaths:known,walking:{ x,y in
                                await counts.call()
                                if delay > 0 { try await Task.sleep(nanoseconds: delay) }
                                return path(x,y,true)
                            }, status:{ await counts.status($0) }).journeys
                        }
                    } catch { errorName = String(describing:error).replacingOccurrences(of:",",with:" ") }
                    let ms = Double(DispatchTime.now().uptimeNanoseconds-start)/1e6
                    let encoder = JSONEncoder()
                    encoder.outputFormatting = [.sortedKeys]
                    let data = try encoder.encode(result)
                    let hash = data.reduce(UInt64(14695981039346656037)) { ($0 ^ UInt64($1)) &* 1099511628211 }
                    let metrics = result.map { "\(Int($0.departure.timeIntervalSince1970)):\(Int($0.arrival.timeIntervalSince1970)):\($0.changes):\($0.walkSeconds)" }.joined(separator:"|")
                    print("\(c.name),\(kind),\(run),\(ms),\(result.count),\(await counts.passes),\(await counts.calls),\(hash),\(errorName)\(metrics)")
                    fflush(stdout)
                }
            }
        }
    }
}
