import Foundation

/// The adaptive icon: the Dock and app-switcher icon in the colors of the
/// user's terminal theme, with the bundled icon's own Liquid Glass.
///
/// Pure rules only — what to paint, and whether to paint at all. The render
/// runs in `macterm-icon-renderer` (`AdaptiveIconRenderer`), the write is
/// `AppIconPresenter`, and `AdaptiveIconController` joins them. Every way the
/// render can fail ends on the bundled icon.
enum AdaptiveIcon {
    typealias Color = AdaptiveIconRequest.Color

    /// The theme colors the icon is painted from.
    struct ThemeColors: Equatable {
        var background: Color
        /// The first sixteen palette entries. Every theme has them: ghostty
        /// fills an entry that a theme leaves out with its default.
        var palette: [Color]
    }

    /// The fills of `AppIcon.icon`, in the order the request carries them.
    struct Paint: Equatable {
        /// The theme's background, behind the icon's glass. The icon's
        /// background is flat, so both ends are the same color.
        var backgroundTop: Color
        var backgroundBottom: Color
        /// Bottom to top, one for each group. Nil keeps the group's bundled
        /// fills: the icon's one group keeps its artwork, and the theme shows
        /// through its glass.
        var layers: [Color?]
        /// The layers with a color of their own. The icon's one group has
        /// none: its artwork keeps its bundled fills.
        var accents: [AdaptiveIconRequest.Accent]
    }

    /// The artwork keeps its bundled fills in every theme: the icon is one
    /// group of one glass layer over the whole icon, and the theme shows
    /// through the group's glass. The request background is the theme's
    /// background color, which the helper sets as the icon's backdrop behind
    /// the glass. In eyesclosed, the theme the icon was drawn in, the paint is
    /// the bundled icon: its background is the icon's own fill, and its
    /// artwork keeps its own colors. Nil when the theme's palette cannot be
    /// read.
    static func paint(for theme: ThemeColors) -> Paint? {
        guard theme.palette.count >= 16 else { return nil }
        return Paint(
            backgroundTop: theme.background,
            backgroundBottom: theme.background,
            layers: [nil],
            accents: []
        )
    }

    /// The global default that holds the system's icon style (System Settings
    /// → Appearance → Icon & widget style). Absent until the user picks one.
    static let iconStyleKey = "AppleIconAppearanceTheme"

    /// Which stack of the icon to paint, from the system's icon style, or nil
    /// when the adaptive icon must step aside.
    ///
    /// The values are the system's own (`Regular`, `Clear` and `Tinted`, each
    /// alone or with `Light`, `Dark` or `Automatic`). Regular with no side
    /// follows the system appearance, the way the Dock does. Clear and Tinted
    /// get nil: the system draws the bundled icon in those styles itself, and
    /// a theme-colored icon would stand apart from every other icon in the
    /// Dock. A value this rule does not know also gets nil, because the
    /// bundled icon is always right.
    static func appearance(iconStyle: String?, systemScheme: ThemeResolver.Scheme) -> AdaptiveIconRequest.Appearance? {
        let followsSystem: AdaptiveIconRequest.Appearance = systemScheme == .dark ? .dark : .light
        switch iconStyle {
        case nil,
             "Regular",
             "RegularAutomatic": return followsSystem
        case "RegularLight": return .light
        case "RegularDark": return .dark
        default: return nil
        }
    }

    /// Why the Dock shows the bundled icon and not the adaptive icon. The
    /// preview shows the same image in each case: the toggle says that the
    /// setting is off, and its description says that it has no effect in a
    /// Clear or Tinted icon style.
    enum StandIn: Equatable {
        /// `Preferences.adaptiveIcon` is off.
        case disabled
        /// This run cannot render: before macOS 26, a hermetic run, a render
        /// that failed, a theme color or a catalog that cannot be read.
        case unavailable
        /// The system's icon style is Clear, Tinted, or a value we do not know.
        case iconStyle
    }

    /// What the Dock shows.
    enum Decision: Equatable {
        /// The bundled icon, and why.
        case bundled(StandIn)
        /// The bundled icon, repainted in the theme for this stack.
        case adaptive(AdaptiveIconRequest.Appearance)
    }

    /// - Parameters:
    ///   - enabled: `Preferences.adaptiveIcon`.
    ///   - supported: whether this run can render at all (`isSupported`).
    ///   - systemScheme: read only after the setting and the support allow
    ///     the adaptive icon. The caller reads it
    ///     from `GhosttyApp.shared`, and a run with the icon off (a unit test
    ///     that flips the setting) must not start libghostty for it.
    static func decide(
        enabled: Bool,
        supported: Bool,
        iconStyle: String?,
        systemScheme: () -> ThemeResolver.Scheme
    ) -> Decision {
        guard enabled else { return .bundled(.disabled) }
        guard supported else { return .bundled(.unavailable) }
        guard let appearance = appearance(iconStyle: iconStyle, systemScheme: systemScheme()) else {
            return .bundled(.iconStyle)
        }
        return .adaptive(appearance)
    }

    /// The stacks that the preview in Settings shows for an adaptive icon,
    /// light first: the one the Dock shows, and the other one where the
    /// system draws both. That is an icon style that follows the system
    /// appearance. The controller drops the other one when its colors cannot
    /// be read with certainty (`GhosttyApp.splitThemeColors`).
    static func previewAppearances(
        shown: AdaptiveIconRequest.Appearance,
        iconStyle: String?
    ) -> [AdaptiveIconRequest.Appearance] {
        let followsSystem = appearance(iconStyle: iconStyle, systemScheme: .light) == .light
            && appearance(iconStyle: iconStyle, systemScheme: .dark) == .dark
        guard followsSystem else { return [shown] }
        return [.light, .dark]
    }

    /// The icon is Liquid Glass, which only macOS 26 and later draw. Hermetic
    /// runs (tests, `MACTERM_BENCHMARK=1`) keep the bundled icon, so that no
    /// helper process runs inside a measurement.
    static var isSupported: Bool {
        systemDrawsGlassIcons && !Preferences.isTestRun && ProcessInfo.processInfo.environment["MACTERM_BENCHMARK"] != "1"
    }

    /// macOS 26 and later. Settings shows the setting only there.
    static var systemDrawsGlassIcons: Bool {
        if #available(macOS 26, *) { true } else { false }
    }
}

extension AdaptiveIcon.ThemeColors {
    /// The colors of a config that libghostty resolved. Nil when the
    /// background or one of the first sixteen palette entries is missing.
    init?(_ colors: GhosttyApp.ResolvedColors) {
        func color(_ rgb: GhosttyApp.ResolvedColors.RGB?) -> AdaptiveIcon.Color? {
            rgb.map { .init(red: Double($0.r) / 255, green: Double($0.g) / 255, blue: Double($0.b) / 255) }
        }
        guard let background = color(colors.background), colors.palette.count >= 16 else { return nil }
        var palette: [AdaptiveIcon.Color] = []
        for entry in colors.palette.prefix(16) {
            guard let entry = color(entry) else { return nil }
            palette.append(entry)
        }
        self.init(background: background, palette: palette)
    }
}
