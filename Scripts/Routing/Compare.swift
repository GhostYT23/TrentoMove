import Foundation
@main struct Compare {
    static func main() throws {
        var seed: UInt64 = 2410027
        func rand(_ n:Int) -> Int {
            seed = seed &* 6364136223846793005 &+ 1442695040888963407
            return Int(seed >> 32) % n
        }
        let date = ServiceClock(timezone:"Europe/Rome").day("20261027")!
        let ids = (0..<8).map { String($0) }
        let stops = Dictionary(uniqueKeysWithValues: ids.map { ($0,Stop(id:$0,code:$0,name:$0,coordinate:Coordinate(46,11),wheelchair:0)) })
        let route = Route(id:"R",shortName:"5",longName:"R",color:"")
        let service = Service(id:"S",start:"20261027",end:"20261027",weekdays:Array(repeating:true,count:7))
        func path(_ a:String, _ b:String) -> WalkPath {
            WalkPath(from:stops[a]!.place,to:stops[b]!.place,seconds:rand(6)*30,meters:1)
        }
        func costs(_ js:[Journey]) -> [String] {
            js.map { "\($0.departure.timeIntervalSince1970) \($0.arrival.timeIntervalSince1970) \($0.changes) \($0.walkSeconds)" }.sorted()
        }
        var diffs = 0, metric = 0, nonempty = 0
        for n in 0..<2000 {
            var trips = [Trip]()
            for i in 0..<16 {
                var t = (11*60+rand(100))*60, calls = [StopTime]()
                for j in 0..<(rand(7)+2) {
                    t += (1+rand(5))*60
                    calls.append(StopTime(stopID:ids[rand(8)],sequence:j,arrival:t,departure:t,pickup:rand(10)==0 ? 1:0,dropOff:rand(10)==0 ? 1:0))
                }
                trips.append(Trip(id:"T\(i)",routeID:"R",serviceID:"S",headsign:"",direction:"0",shapeID:"",times:calls))
            }
            var rules = [TransferRule](), transfers = [WalkPath]()
            for a in ids {
                for b in ids {
                    if a != b && rand(5)==0 { transfers.append(path(a,b)) }
                    if rand(8)==0 { rules.append(TransferRule(from:a,to:b,type:rand(2)+2,minimum:rand(10)*60)) }
                }
            }
            let f = Feed(version:"T",timezone:"Europe/Rome",start:"20261027",end:"20261027",importedAt:date,stops:stops,routes:["R":route],trips:trips,services:[service],exceptions:[],transfers:rules,shapes:[:],warnings:[])
            let a = [path("0","0"),path("0","1")], e = [path("7","7"),path("6","7")]
            let q = RoutingRequest(date:date,mode:SearchMode.allCases[n%4],maxChanges:n%3,maxWalkSeconds:rand(11)*60)
            let old = try LegacyRouter(feed:f).route(q,access:a,egress:e,transfers:transfers)
            let new = try TransitRouter(feed:f).route(q,access:a,egress:e,transfers:transfers)
            if !old.isEmpty { nonempty += 1 }
            if old != new {
                diffs += 1
                if costs(old) != costs(new) { metric += 1 }
                if diffs <= 3 || costs(old) != costs(new) { print(n,old.map(\.id),new.map(\.id)) }
            }
        }
        print("2000 cases, nonempty",nonempty,"diffs",diffs,"metricDiffs",metric)
    }
}
