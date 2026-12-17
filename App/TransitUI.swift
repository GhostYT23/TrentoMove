import SwiftUI
import TransitCore

struct CompactBoardingAdvice: View {
    let journey: Journey
    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "location.fill").foregroundStyle(Color.brand)
            VStack(alignment: .leading, spacing: 4) {
                if let advice = BoardingAdvice(journey: journey) {
                    Text("Fermata consigliata: \(advice.stop.name)").font(.subheadline.weight(.semibold))
                    Text("Palina \(advice.stop.code) · \(Int(advice.walkingMeters.rounded())) m a piedi · verso \(advice.headsign)").font(.caption).foregroundStyle(.secondary)
                } else { Text("Per questo viaggio conviene camminare").font(.subheadline.weight(.semibold)) }
            }
            Spacer(minLength: 0)
        }.padding(12).background(Color.brand.opacity(0.08), in: RoundedRectangle(cornerRadius: 14))
    }
}

extension LiveEstimate {
    var compactLabel: String {
        if let arrival = actualArrival {
            return "Arrivato alle \(arrival.formatted(.dateTime.hour().minute()))"
        }
        switch state {
        case .noData: return "Nessun dato live"
        case .stale: return "Dato non aggiornato"
        case .unmatched: return "Corsa non associata"
        default: return label
        }
    }
    var tint: Color {
        switch state {
        case .onTime: return .brand
        case .early: return .blue
        case .late: return .orange
        case .cancelled, .skipped: return .red
        default: return .secondary
        }
    }
    var symbol: String {
        switch state {
        case .onTime: return "checkmark.circle.fill"
        case .early: return "backward.end.fill"
        case .late: return "clock.badge.exclamationmark"
        case .cancelled, .skipped: return "xmark.circle.fill"
        default: return "antenna.radiowaves.left.and.right.slash"
        }
    }
}

// Explicit icon sizing prevents SF Symbols inheriting a stretched label proposal.
struct LiveBadge: View {
    let estimate: LiveEstimate?
    var fallback = "Solo orario programmato"
    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Image(systemName: estimate?.symbol ?? "clock")
                .font(.caption.weight(.semibold)).frame(width: 16, height: 16)
            VStack(alignment: .leading, spacing: 3) {
                Text(estimate?.compactLabel ?? fallback).font(.caption.weight(.semibold))
                if let delay = estimate?.actualDelayLabel { Text(delay).font(.caption2) }
            }.fixedSize(horizontal: false, vertical: true)
        }
        .foregroundStyle(estimate?.tint ?? .secondary)
        .padding(.horizontal, 9).padding(.vertical, 5)
        .background((estimate?.tint ?? Color.secondary).opacity(0.10), in: RoundedRectangle(cornerRadius: 9))
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel([estimate?.compactLabel ?? fallback, estimate?.actualDelayLabel].compactMap { $0 }.joined(separator: ". "))
    }
}

struct TimetableColumns: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    let scheduled: Date
    let estimate: LiveEstimate?
    var headers = true
    var body: some View {
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 6))
            : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: 18))
        layout {
            timeCell("Teorico", date: scheduled, tint: .secondary)
            if let actual = estimate?.actualArrival {
                timeCell("Arrivato alle", date: actual, tint: estimate?.tint ?? .secondary)
            } else { timeCell("Stimato", date: estimate?.predicted, tint: estimate?.tint ?? .secondary) }
        }
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Teorico \(scheduled.formatted(.dateTime.hour().minute())). \(estimate?.actualArrival == nil ? "Stimato" : "Arrivato alle") \(estimate?.predicted?.formatted(.dateTime.hour().minute()) ?? "non disponibile")")
    }
    private func timeCell(_ title: String, date: Date?, tint: Color) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            if headers { Text(title).font(.caption2).foregroundStyle(.secondary).fixedSize() }
            Group {
                if let date { Text(date, format: .dateTime.hour().minute()) }
                else { Text("—") }
            }.font(.subheadline.monospacedDigit().weight(.semibold)).foregroundStyle(tint).fixedSize()
        }
    }
}

struct ArrivalReceipt: View {
    let scheduled: Date
    let estimate: LiveEstimate
    var compact = false
    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            if let arrival = estimate.actualArrival {
                Text("Arrivato alle \(arrival.formatted(.dateTime.hour().minute()))")
                    .font(compact ? .subheadline.weight(.bold) : .headline)
                    .monospacedDigit().foregroundStyle(estimate.tint)
                    .fixedSize(horizontal: false, vertical: true)
                Text(estimate.actualDelayLabel ?? "Scarto non disponibile")
                    .font(.caption.weight(.semibold)).foregroundStyle(estimate.tint)
                Text("Teorico \(scheduled.formatted(.dateTime.hour().minute()))")
                    .font(.caption2.monospacedDigit()).foregroundStyle(.secondary)
                if let uncertainty = estimate.arrivalUncertainty {
                    if uncertainty > 0 {
                        Text("Precisione del rilevamento: \(uncertainty) s").font(.caption2).foregroundStyle(.secondary)
                    }
                } else {
                    Text("Precisione del rilevamento non indicata").font(.caption2).foregroundStyle(.secondary)
                }
            }
        }.accessibilityElement(children: .combine)
    }
}

struct TimetableSummary: View {
    let scheduled: Date
    let estimate: LiveEstimate?
    let fallback: String
    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            if let estimate, estimate.actualArrival != nil {
                ArrivalReceipt(scheduled: scheduled, estimate: estimate)
            } else {
                TimetableColumns(scheduled: scheduled, estimate: estimate)
                LiveBadge(estimate: estimate, fallback: fallback)
            }
        }.frame(maxWidth: .infinity, alignment: .leading)
            .fixedSize(horizontal: false, vertical: true)
    }
}

struct ArrivalCountdown: View {
    let date: Date
    let predicted: Bool
    let departure: Bool
    let now: Date
    var body: some View {
        let seconds = date.timeIntervalSince(now)
        VStack(alignment: .trailing, spacing: 2) {
            if seconds >= 0 && seconds < 60 {
                Text("<1 min").font(.system(.title3, design: .rounded).bold())
            } else if seconds >= 60 && seconds < 3600 {
                Text("\(Int(ceil(seconds/60))) min").font(.system(.title3, design: .rounded).bold())
            } else if seconds >= 3600 {
                Text(date, format: .dateTime.hour().minute()).font(.system(.title3, design: .rounded).bold())
            } else { Text("Orario trascorso").font(.caption) }
            Text(predicted ? (departure ? "alla partenza" : "all’arrivo") : "da orario").font(.caption2).foregroundStyle(.secondary)
        }.fixedSize(horizontal: true, vertical: false).accessibilityElement(children: .combine)
    }
}

struct ArrivalBoardRow: View {
    @EnvironmentObject private var realtime: RealtimeStore
    let item: BoardArrival
    let now: Date
    let live: Bool
    var body: some View {
        VStack(alignment: .leading, spacing: 11) {
            HStack(alignment: .top, spacing: 12) {
                RouteBadge(route: item.departure.occurrence.route)
                VStack(alignment: .leading, spacing: 4) {
                    Text("Verso \(item.departure.occurrence.trip.headsign)").font(.subheadline.weight(.semibold)).foregroundStyle(.primary)
                    Text(item.scheduled, format: .dateTime.day().month()).font(.caption2).foregroundStyle(.secondary)
                }
                Spacer(minLength: 2)
                if live && item.estimate?.actualArrival == nil && item.estimate?.state != .cancelled && item.estimate?.state != .skipped {
                    ArrivalCountdown(date: item.expected, predicted: item.estimate?.predicted != nil, departure: item.departure.occurrence.isOrigin(item.departure.time), now: now)
                }
            }
            if item.departure.occurrence.isOrigin(item.departure.time) {
                Text("Partenza dal capolinea").font(.caption.weight(.semibold))
            }
            TimetableSummary(scheduled: item.scheduled, estimate: item.estimate, fallback: live ? realtime.unavailableLabel : "Orario programmato")
            if let observed = item.estimate?.observedAt {
                Text("Rilevato alle \(observed.formatted(.dateTime.hour().minute().second()))").font(.caption2).foregroundStyle(.secondary)
            }
        }.padding(.vertical, 7)
    }
}

// Anchors keep the single rail connected across variable-height rows and rotation.
struct StopNodeAnchors: PreferenceKey {
    static var defaultValue: [Int: Anchor<CGPoint>] { [:] }
    static func reduce(value: inout [Int: Anchor<CGPoint>], nextValue: () -> [Int: Anchor<CGPoint>]) {
        value.merge(nextValue(), uniquingKeysWith: { _, new in new })
    }
}

struct TimetableStopRow: View {
    @EnvironmentObject private var realtime: RealtimeStore
    let run: TripOccurrence
    let time: StopTime
    let stop: Stop
    let selected: Bool
    let first: Bool
    let last: Bool
    let progress: TripProgress?
    let now: Date
    private var estimate: LiveEstimate? { realtime.estimate(run, time, now: now) }
    private var active: Bool { progress?.sequence == time.sequence }
    private var passed: Bool { progress.map { time.sequence < $0.sequence } ?? false }
    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            Text(stop.name).font(.subheadline.weight(active ? .bold : .semibold))
                .foregroundStyle(passed ? .secondary : .primary)
                .fixedSize(horizontal: false, vertical: true)
            if run.isOrigin(time) {
                Text("Partenza").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
            }
            if let estimate, estimate.actualArrival != nil {
                ArrivalReceipt(scheduled: run.scheduled(time), estimate: estimate, compact: true)
            } else {
                TimetableColumns(scheduled: run.displayTime(time), estimate: estimate)
                Text(estimate?.compactLabel ?? realtime.unavailableLabel)
                    .font(.caption2).foregroundStyle(estimate?.tint ?? .secondary)
            }
            HStack(spacing: 8) {
                Text("Palina \(stop.code)").foregroundStyle(.secondary)
                if selected { Text("La tua fermata").fontWeight(.semibold).foregroundStyle(.primary) }
            }.font(.caption2).fixedSize(horizontal: false, vertical: true)
            if active {
                Text(progress?.phase == .atStop ? "Bus qui · posizione stimata" : "Bus in arrivo · posizione stimata").font(.caption.weight(.semibold)).foregroundStyle(Color.railBlue)
            }
            if !run.isOrigin(time) && time.departure != time.arrival {
                Text("Partenza teorica \(run.scheduled(time, departure: true).formatted(.dateTime.hour().minute()))")
                    .font(.caption2).foregroundStyle(.secondary)
            }
            if time.pickup != 0 { Text("Salita non disponibile o su prenotazione").font(.caption2).foregroundStyle(.secondary) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.leading, 64).padding(.trailing, 16).padding(.vertical, 15)
        .background(active ? Color.railBlue.opacity(0.13) : Color.clear)
        .overlay(alignment: .trailing) {
            if active {
                RoundedRectangle(cornerRadius: 2).fill(Color.railBlue).frame(width: 3)
                    .padding(.vertical, 10).padding(.trailing, 5).accessibilityHidden(true)
            }
        }
        .overlay(alignment: .topLeading) {
            Circle().fill(Color.railBlue).frame(width: 15, height: 15)
                .padding(4.5).background(Circle().fill(Color.railBorder))
                .anchorPreference(key: StopNodeAnchors.self, value: .center) { [time.sequence: $0] }
                .padding(.leading, first ? 8 : (last ? 32 : 20)).padding(.top, 14)
                .allowsHitTesting(false).accessibilityHidden(true)
        }
        .overlay(alignment: .bottom) {
            if !last { Divider().padding(.leading, 64) }
        }
        .accessibilityElement(children: .combine)
    }
}

extension Color {
    static let railBlue = Color(red: 0.01, green: 0.62, blue: 0.82)
    static let railBorder = Color(uiColor: .systemGray5)
}

struct StopRail: View {
    let anchors: [Int: Anchor<CGPoint>]
    let sequences: [Int]
    var body: some View {
        GeometryReader { geometry in
            let nodes = sequences.compactMap { anchors[$0].map { geometry[$0] } }
                .map { RailPoint(Double($0.x), Double($0.y)) }
            let points = TransitRail.path(nodes: nodes)
            let line = Path { path in
                if let first = points.first {
                    path.move(to: CGPoint(x: first.x, y: first.y))
                    for point in points.dropFirst() { path.addLine(to: CGPoint(x: point.x, y: point.y)) }
                }
            }
            line.stroke(Color.railBorder, style: StrokeStyle(lineWidth: 7, lineCap: .round, lineJoin: .round))
            line.stroke(Color.railBlue, style: StrokeStyle(lineWidth: 3, lineCap: .round, lineJoin: .round))
        }.allowsHitTesting(false).accessibilityHidden(true)
    }
}

struct BusRailMarker: View {
    let anchors: [Int: Anchor<CGPoint>]
    let sequences: [Int]
    let progress: TripProgress?
    var body: some View {
        GeometryReader { geometry in
            let nodes = sequences.compactMap { anchors[$0].map { geometry[$0] } }
                .map { RailPoint(Double($0.x), Double($0.y)) }
            if nodes.count == sequences.count, let progress,
               let index = sequences.firstIndex(of: progress.sequence),
               let point = TransitRail.marker(nodes: nodes, targetIndex: index, stopped: progress.phase == .atStop, fraction: progress.fraction) {
                PulsingBusDot()
                .position(x: point.x, y: point.y)
            }
        }.allowsHitTesting(false).accessibilityHidden(true)
    }
}

/// Only the marker redraws; the row layout and connected rail stay still.
struct PulsingBusDot: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30.0, paused: reduceMotion || scenePhase != .active)) { context in
            let cycle = context.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 1.5) / 1.5
            let pulse = reduceMotion || scenePhase != .active ? 0.5 : (sin(cycle * 2 * .pi) + 1) / 2
            ZStack {
                Circle().fill(Color.railBlue.opacity(0.16 + 0.12 * (1 - pulse)))
                    .frame(width: 29 + 11 * pulse, height: 29 + 11 * pulse)
                Circle().stroke(Color.railBlue.opacity(0.55 * (1 - pulse)), lineWidth: 2)
                    .frame(width: 28 + 10 * pulse, height: 28 + 10 * pulse)
                Circle().fill(Color.railBlue).frame(width: 22, height: 22)
                    .overlay(Circle().stroke(.white, lineWidth: 3))
                    .shadow(color: Color.railBlue.opacity(0.6), radius: 5 + 3 * pulse)
            }.frame(width: 40, height: 40)
        }
        .frame(width: 40, height: 40).allowsHitTesting(false).accessibilityHidden(true)
    }
}
