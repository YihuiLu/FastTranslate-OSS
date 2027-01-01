import AppKit
import SwiftUI

enum AppTheme: String, CaseIterable {
    case system, light, dark

    var title: String {
        switch self {
        case .system: return "跟随系统"
        case .light: return "浅色"
        case .dark: return "深色"
        }
    }

    var symbol: String {
        switch self {
        case .system: return "circle.lefthalf.filled"
        case .light: return "sun.max.fill"
        case .dark: return "moon.fill"
        }
    }

    var appearance: NSAppearance? {
        switch self {
        case .system: return nil
        case .light: return NSAppearance(named: .aqua)
        case .dark: return NSAppearance(named: .darkAqua)
        }
    }
}

@MainActor
final class ThemeSettings: ObservableObject {
    static let shared = ThemeSettings()
    private static let key = "appTheme"

    @Published var selection: AppTheme {
        didSet {
            UserDefaults.standard.set(selection.rawValue, forKey: Self.key)
            NSApp.appearance = selection.appearance
        }
    }

    private init() {
        selection = AppTheme(rawValue: UserDefaults.standard.string(forKey: Self.key) ?? "") ?? .system
    }
}

struct ThemePicker: View {
    @ObservedObject private var theme = ThemeSettings.shared

    var body: some View {
        Picker("外观", selection: $theme.selection) {
            ForEach(AppTheme.allCases, id: \.self) { option in
                Label(option.title, systemImage: option.symbol).tag(option)
            }
        }
        .help("切换外观，当前为\(theme.selection.title)")
    }
}

extension Color {
    static let captionAccent = Color(nsColor: NSColor(name: nil) { appearance in
        appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
            ? NSColor(srgbRed: 0.14, green: 0.86, blue: 0.78, alpha: 1)
            : NSColor(srgbRed: 0, green: 0.43, blue: 0.39, alpha: 1)
    })
}

extension Color {
    static let ftBlue = Color(nsColor: NSColor(name: nil) { appearance in
        appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
            ? NSColor(srgbRed: 0.565, green: 0.714, blue: 1, alpha: 1)
            : NSColor(srgbRed: 0.149, green: 0.349, blue: 0.863, alpha: 1)
    })
    static let ftSurface = Color(nsColor: .textBackgroundColor)
    static let ftCanvas = Color(nsColor: NSColor(name: nil) { appearance in
        appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
            ? NSColor(srgbRed: 0.055, green: 0.078, blue: 0.133, alpha: 1)
            : NSColor(srgbRed: 0.965, green: 0.973, blue: 0.988, alpha: 1)
    })
}

struct FTBrand: View {
    var body: some View {
        HStack(spacing: 7) {
            Image(nsImage: NSApp.applicationIconImage)
                .resizable().frame(width: 37, height: 37)
            Text("FastTranslate").font(.system(size: 16, weight: .bold, design: .rounded))
        }
        .accessibilityElement(children: .combine)
    }
}

struct FTIconButton: View {
    let title: String
    let icon: String
    var action: () -> Void

    init(_ title: String, _ icon: String, action: @escaping () -> Void) {
        self.title = title
        self.icon = icon
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            Image(systemName: icon).font(.system(size: 15, weight: .medium))
                .frame(width: 26, height: 26).contentShape(Rectangle())
        }
        .buttonStyle(.borderless)
        .accessibilityLabel(title)
        .help(title)
    }
}

extension Color {
    static let ftTint = Color.ftBlue.opacity(0.10)
    static let ftBorder = Color.primary.opacity(0.10)
}
