import SwiftUI

/// Spacing shared by the menu's building blocks, matching macOS's own menu bar extras.
enum MenuMetrics {
    /// Inset of text from the edge of a row's hover highlight.
    static let rowInset: CGFloat = 9
    static let badgeSize: CGFloat = 26
}

/// A row in the style of the Wi-Fi and Sound menus: a round badge, a title and optional detail on the right.
///
/// A selected row fills its badge with the accent colour. Rows with an action highlight on hover.
struct MenuRow: View {
    let symbol: String
    let title: String
    var detail: String? = nil
    var isSelected = false
    var symbolColor: Color = .primary
    var action: (() -> Void)? = nil

    @State private var isHovering = false

    var body: some View {
        if let action {
            Button(action: action) { content }
                .buttonStyle(.plain)
                .onHover { isHovering = $0 }
                .accessibilityAddTraits(isSelected ? .isSelected : [])
        } else {
            content
                .accessibilityElement(children: .combine)
        }
    }

    private var content: some View {
        HStack(spacing: 8) {
            ZStack {
                Circle()
                    .fill(isSelected ? AnyShapeStyle(.tint) : AnyShapeStyle(.fill.tertiary))
                Image(systemName: symbol)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(isSelected ? .white : symbolColor)
            }
            .frame(width: MenuMetrics.badgeSize, height: MenuMetrics.badgeSize)
            .accessibilityHidden(true)

            Text(title)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 8)
            if let detail {
                Text(detail)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, MenuMetrics.rowInset)
        .padding(.vertical, 3)
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
        .background(HoverHighlight(isVisible: isHovering))
    }
}

/// A small secondary heading over a group of rows, with an optional control on the right.
struct MenuSectionHeader<Accessory: View>: View {
    let title: String
    @ViewBuilder var accessory: Accessory

    var body: some View {
        HStack {
            Text(title)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.secondary)
                .accessibilityAddTraits(.isHeader)
            Spacer()
            accessory
        }
        .padding(.horizontal, MenuMetrics.rowInset)
        .padding(.top, 4)
        .padding(.bottom, 2)
    }
}

extension MenuSectionHeader where Accessory == EmptyView {
    init(_ title: String) {
        self.init(title: title) { EmptyView() }
    }
}

/// A plain text item at the foot of the menu, such as "Settings…".
struct MenuItemButton: View {
    let title: String
    let action: () -> Void

    @State private var isHovering = false

    init(_ title: String, action: @escaping () -> Void) {
        self.title = title
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            Text(title)
                .padding(.horizontal, MenuMetrics.rowInset)
                .padding(.vertical, 3)
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
                .background(HoverHighlight(isVisible: isHovering))
        }
        .buttonStyle(.plain)
        .onHover { isHovering = $0 }
    }
}

/// A separator inset to line up with the menu's text.
struct MenuDivider: View {
    var body: some View {
        Divider()
            .padding(.horizontal, MenuMetrics.rowInset)
            .padding(.vertical, 5)
    }
}

private struct HoverHighlight: View {
    let isVisible: Bool

    var body: some View {
        RoundedRectangle(cornerRadius: 6, style: .continuous)
            .fill(isVisible ? AnyShapeStyle(.fill.tertiary) : AnyShapeStyle(.clear))
    }
}
