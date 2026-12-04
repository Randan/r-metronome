import SwiftUI

struct AppThemeModifier: ViewModifier {
    var theme: AppTheme

    func body(content: Content) -> some View {
        // The appearance is set on the app and on every window explicitly.
        // `preferredColorScheme(nil)` does not clear an appearance SwiftUI
        // gave the window earlier, so "system" would stay light or dark.
        content
            .onChange(of: theme, initial: true) {
                Self.apply(theme)
                DispatchQueue.main.async { Self.apply(theme) }
            }
    }

    @MainActor
    static func apply(_ theme: AppTheme) {
        NSApp.appearance = theme.appearance
        for window in NSApp.windows {
            window.appearance = theme.appearance
        }
    }
}

struct PopupSelector<Option: Hashable, LabelContent: View>: View {
    var selection: Binding<Option>
    var options: [Option]
    var title: (Option) -> String
    @ViewBuilder var label: (String) -> LabelContent

    // Read so the dropdown is re-evaluated when the app language changes:
    // its other inputs (binding, options, key path) stay equal, and SwiftUI
    // would otherwise keep the old, untranslated title.
    @Environment(\.locale) private var locale

    var body: some View {
        let _ = locale
        Menu {
            ForEach(options, id: \.self) { option in
                Button {
                    selection.wrappedValue = option
                } label: {
                    if option == selection.wrappedValue {
                        Label(title(option), systemImage: "checkmark")
                    } else {
                        Text(title(option))
                    }
                }
            }
        } label: {
            HStack(spacing: 10) {
                label(title(selection.wrappedValue))
                    .lineLimit(1)
                Spacer(minLength: 8)
                Image(systemName: "chevron.up.chevron.down")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.secondary)
            }
            .foregroundStyle(.primary)
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
            .frame(minWidth: 170)
            .background {
                RoundedRectangle(cornerRadius: 8)
                    .fill(Color(nsColor: .controlBackgroundColor))
            }
            .overlay {
                RoundedRectangle(cornerRadius: 8)
                    .stroke(Color.primary.opacity(0.08), lineWidth: 1)
            }
            .contentShape(RoundedRectangle(cornerRadius: 8))
        }
        .buttonStyle(.plain)
    }
}

struct PrimaryTransportButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.controlActiveState) private var controlActiveState

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.headline)
            .foregroundStyle(foregroundColor)
            .padding(.horizontal, 22)
            .padding(.vertical, 9)
            .background {
                Capsule()
                    .fill(backgroundColor(isPressed: configuration.isPressed))
            }
            .overlay {
                Capsule()
                    .stroke(.white.opacity(0.18), lineWidth: 1)
            }
            .contentShape(Capsule())
    }

    private var foregroundColor: Color {
        guard isEnabled else { return .secondary }
        return isWindowActive ? .white : .primary
    }

    private func backgroundColor(isPressed: Bool) -> Color {
        guard isEnabled else { return Color.secondary.opacity(0.18) }
        if isWindowActive {
            return Color.appAccent.opacity(isPressed ? 0.82 : 1.0)
        }
        return Color.secondary.opacity(isPressed ? 0.28 : 0.18)
    }

    private var isWindowActive: Bool {
        controlActiveState != .inactive
    }
}

extension Color {
    static let appAccent = Color(red: 212.0 / 255.0, green: 87.0 / 255.0, blue: 15.0 / 255.0)
}
