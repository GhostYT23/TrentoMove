import SwiftUI

/// Do not create a native map until its container has a finite, nonzero layout.
/// This is a defensive layout fix, not proof of the cause of a Metal assertion.
struct StableMapSurface<Content: View>: View {
    @ViewBuilder let content: () -> Content
    @State private var renderingSize: CGSize?
    var body: some View {
        GeometryReader { geometry in
            let size = geometry.size
            let valid = size.width.isFinite && size.height.isFinite && size.width > 1 && size.height > 1
            ZStack {
                Color(uiColor: .secondarySystemBackground)
                if let renderingSize {
                    content().frame(width: renderingSize.width, height: renderingSize.height)
                }
            }
            .clipped()
            .task(id: size) {
                // A temporary zero-size layout must not tear down the native map.
                // Keep its last valid size and identity until layout becomes valid again.
                guard valid else { return }
                await Task.yield()
                guard !Task.isCancelled else { return }
                var transaction = Transaction(); transaction.disablesAnimations = true
                withTransaction(transaction) { renderingSize = size }
            }
        }
    }
}
