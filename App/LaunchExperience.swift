import SwiftUI

/// The native map is mounted at its final size; only this lightweight overlay animates.
struct LaunchExperience: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var showIntro = true
    @State private var homeReady = false
    @State private var started = false
    @State private var progress: CGFloat = 0
    @State private var titleVisible = false
    @State private var veilOpacity = 1.0

    var body: some View {
        ZStack {
            Color(uiColor: .systemBackground).ignoresSafeArea()
            if homeReady {
                RootView()
                    .allowsHitTesting(!showIntro)
                    .accessibilityHidden(showIntro)
            }
            if showIntro {
                intro.opacity(veilOpacity).zIndex(1)
            }
        }
        .task { await open() }
    }

    private var intro: some View {
        GeometryReader { geometry in
            ZStack {
                Color(red: 0.035, green: 0.12, blue: 0.105).ignoresSafeArea()
                LaunchStreetGrid().stroke(.white.opacity(0.045), lineWidth: 1).ignoresSafeArea()
                Circle().fill(Color.brandFill.opacity(0.28))
                    .frame(width: 380, height: 380).blur(radius: 65)
                    .offset(x: 140, y: -210)
                VStack(spacing: geometry.size.height < 500 ? 18 : 28) {
                    LaunchRouteMark(progress: progress)
                        .frame(width: geometry.size.height < 500 ? 180 : 224, height: geometry.size.height < 500 ? 120 : 180)
                        .accessibilityHidden(true)
                    VStack(spacing: 10) {
                        (Text("trento").fontWeight(.bold) + Text(" move").fontWeight(.light))
                            .font(.system(size: 38, design: .rounded)).tracking(-1.5)
                        Text("La città, a portata di bus.")
                            .font(.subheadline).foregroundStyle(.white.opacity(0.66))
                    }
                    .opacity(titleVisible ? 1 : 0)
                    .offset(y: titleVisible || reduceMotion ? 0 : 10)
                }
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .offset(y: geometry.size.height > 500 ? -25 : 0)
                VStack {
                    Spacer()
                    Text("TRENTO · MOBILITÀ URBANA").font(.system(size: 10, weight: .semibold, design: .rounded))
                        .tracking(2.4).foregroundStyle(.white.opacity(0.4)).padding(.bottom, 28)
                }.accessibilityHidden(true)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Trento Move. Apertura dell’app.")
    }

    @MainActor private func open() async {
        // Also prevents the introduction replaying on tab changes or foregrounding.
        guard !started else { return }
        started = true
        do {
            if reduceMotion {
                progress = 1; titleVisible = true
                try await Task.sleep(for: .milliseconds(180))
            } else {
                try await Task.sleep(for: .milliseconds(80))
                withAnimation(.easeInOut(duration: 1.05)) { progress = 1 }
                withAnimation(.easeOut(duration: 0.4).delay(0.15)) { titleVisible = true }
                try await Task.sleep(for: .milliseconds(1150))
            }
            // No scale/blur/geometry transition on MapKit's rendering surface.
            var transaction = Transaction(); transaction.disablesAnimations = true
            withTransaction(transaction) { homeReady = true }
            await Task.yield()
            withAnimation(.easeOut(duration: reduceMotion ? 0.12 : 0.3)) { veilOpacity = 0 }
            try await Task.sleep(for: .milliseconds(reduceMotion ? 120 : 300))
            showIntro = false
        } catch {
            // A cancelled view task must never leave an opaque splash blocking the app.
            homeReady = true; veilOpacity = 0; showIntro = false
        }
    }
}

private struct LaunchRoute: Shape {
    var progress: CGFloat = 1
    func path(in rect: CGRect) -> Path {
        let t = min(1, max(0, progress)), u = 1-t
        let p0 = CGPoint(x: rect.width*0.13, y: rect.height*0.78)
        let p1 = CGPoint(x: rect.width*0.83, y: rect.height*0.78)
        let p2 = CGPoint(x: rect.width*0.17, y: rect.height*0.22)
        let first = CGPoint(x: u*p0.x+t*p1.x, y: u*p0.y+t*p1.y)
        let middle = CGPoint(x: u*p1.x+t*p2.x, y: u*p1.y+t*p2.y)
        let second = CGPoint(x: u*first.x+t*middle.x, y: u*first.y+t*middle.y)
        return Path { path in
            path.move(to: p0)
            path.addCurve(to: Self.point(t, in: rect.size), control1: first, control2: second)
        }
    }
    static func point(_ t: CGFloat, in size: CGSize) -> CGPoint {
        let t = min(1, max(0, t)), u = 1-t
        let x = u*u*u*0.13 + 3*u*u*t*0.83 + 3*u*t*t*0.17 + t*t*t*0.87
        let y = u*u*u*0.78 + 3*u*u*t*0.78 + 3*u*t*t*0.22 + t*t*t*0.22
        return CGPoint(x: x*size.width, y: y*size.height)
    }
}

private struct LaunchRouteMark: View, Animatable {
    var progress: CGFloat
    var animatableData: CGFloat { get { progress } set { progress = newValue } }
    private let mint = Color(red: 0.53, green: 0.94, blue: 0.77)
    var body: some View {
        GeometryReader { geometry in
            ZStack {
                LaunchRoute().stroke(.white.opacity(0.10), style: StrokeStyle(lineWidth: 8, lineCap: .round))
                LaunchRoute(progress: progress).stroke(mint, style: StrokeStyle(lineWidth: 8, lineCap: .round))
                Circle().fill(mint).frame(width: 13, height: 13)
                    .position(LaunchRoute.point(0, in: geometry.size))
                Circle().stroke(mint.opacity(0.35 + Double(progress)*0.65), lineWidth: 2)
                    .frame(width: 34, height: 34).position(LaunchRoute.point(1, in: geometry.size))
                Image(systemName: "bus.fill").font(.system(size: 21, weight: .semibold))
                    .foregroundStyle(Color(red: 0.035, green: 0.12, blue: 0.105))
                    .frame(width: 48, height: 48)
                    .background(mint, in: RoundedRectangle(cornerRadius: 16))
                    .overlay(RoundedRectangle(cornerRadius: 16).stroke(.white.opacity(0.55), lineWidth: 1))
                    .position(LaunchRoute.point(progress, in: geometry.size))
            }
        }
    }
}

private struct LaunchStreetGrid: Shape {
    func path(in rect: CGRect) -> Path {
        Path { path in
            for x in stride(from: CGFloat(-200), through: rect.width + 200, by: 58) {
                path.move(to: CGPoint(x: x, y: 0))
                path.addLine(to: CGPoint(x: x+rect.height*0.18, y: rect.height))
            }
            for y in stride(from: CGFloat(0), through: rect.height, by: 74) {
                path.move(to: CGPoint(x: 0, y: y))
                path.addLine(to: CGPoint(x: rect.width, y: y-rect.width*0.12))
            }
        }
    }
}
