import SwiftUI
import AppKit

/// Pure-SwiftUI horizontal split container with a draggable divider.
/// Avoids nesting AppKit `HSplitView` inside `NavigationSplitView`, which breaks
/// macOS 26 sidebar glass margins and clips inner panes.
struct ResizableSplitView<Leading: View, Trailing: View>: View {
    let minLeadingWidth: CGFloat
    let maxLeadingWidth: CGFloat
    let minTrailingWidth: CGFloat
    @State private var leadingWidth: CGFloat
    @State private var dragStartWidth: CGFloat?
    @State private var isHoveringDivider: Bool = false

    private let leading: () -> Leading
    private let trailing: () -> Trailing

    init(
        initialLeadingWidth: CGFloat,
        minLeadingWidth: CGFloat,
        maxLeadingWidth: CGFloat,
        minTrailingWidth: CGFloat = 280,
        @ViewBuilder leading: @escaping () -> Leading,
        @ViewBuilder trailing: @escaping () -> Trailing
    ) {
        self.minLeadingWidth = minLeadingWidth
        self.maxLeadingWidth = maxLeadingWidth
        self.minTrailingWidth = minTrailingWidth
        _leadingWidth = State(initialValue: initialLeadingWidth)
        self.leading = leading
        self.trailing = trailing
    }

    var body: some View {
        GeometryReader { geo in
            let maxAllowedLeading = max(minLeadingWidth, min(maxLeadingWidth, geo.size.width - minTrailingWidth - 1))
            let clampedLeading = min(max(leadingWidth, minLeadingWidth), maxAllowedLeading)

            HStack(spacing: 0) {
                leading()
                    .frame(width: clampedLeading, height: geo.size.height, alignment: .topLeading)
                    .clipped()

                ZStack {
                    Rectangle()
                        .fill(isHoveringDivider ? ChiffresTheme.inkSecondary.opacity(0.5) : ChiffresTheme.hairline)
                        .frame(width: 1)
                }
                .frame(width: 7, height: geo.size.height)
                .contentShape(Rectangle())
                .padding(.horizontal, -3)
                .zIndex(2)
                .onHover { hovering in
                    isHoveringDivider = hovering
                    if hovering {
                        NSCursor.resizeLeftRight.push()
                    } else {
                        NSCursor.pop()
                    }
                }
                .gesture(
                    DragGesture(minimumDistance: 1)
                        .onChanged { value in
                            if dragStartWidth == nil {
                                dragStartWidth = clampedLeading
                            }
                            let proposed = (dragStartWidth ?? clampedLeading) + value.translation.width
                            leadingWidth = min(max(proposed, minLeadingWidth), maxAllowedLeading)
                        }
                        .onEnded { _ in
                            dragStartWidth = nil
                        }
                )

                trailing()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .clipped()
            }
        }
    }
}
