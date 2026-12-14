import Foundation
@testable import Macterm
import Testing

struct AdaptiveIconTests {
    private typealias Color = AdaptiveIcon.Color

    private static func hex(_ value: Int) -> Color {
        Color(
            red: Double((value >> 16) & 0xFF) / 255,
            green: Double((value >> 8) & 0xFF) / 255,
            blue: Double(value & 0xFF) / 255
        )
    }

    private static func theme(_ background: Int, _ palette: [Int]) -> AdaptiveIcon.ThemeColors {
        AdaptiveIcon.ThemeColors(background: hex(background), palette: palette.map(hex))
    }

    /// The theme the icon is drawn in, and the default theme.
    private static let eyesclosed = theme(0x111214, [
        0x383B4A, 0xFFABA2, 0x779BB0, 0xECD8AE, 0xB7C8CB, 0x9A9DAE, 0xD8D0D0, 0xBBBCC7,
        0x696D7D, 0xFFABA2, 0x779BB0, 0xECD8AE, 0xB7C8CB, 0x9A9DAE, 0xD8D0D0, 0xCDCFD1,
    ])
    private static let rosePine = theme(0x191724, [
        0x26233A, 0xEB6F92, 0x31748F, 0xF6C177, 0x9CCFD8, 0xC4A7E7, 0xEBBCBA, 0xE0DEF4,
        0x6E6A86, 0xEB6F92, 0x31748F, 0xF6C177, 0x9CCFD8, 0xC4A7E7, 0xEBBCBA, 0xE0DEF4,
    ])
    private static let gruvboxDark = theme(0x282828, [
        0x282828, 0xCC241D, 0x98971A, 0xD79921, 0x458588, 0xB16286, 0x689D6A, 0xA89984,
        0x928374, 0xFB4934, 0xB8BB26, 0xFABD2F, 0x83A598, 0xD3869B, 0x8EC07C, 0xEBDBB2,
    ])
    /// A light theme: its background is white.
    private static let gitHubLight = theme(0xFFFFFF, [
        0x24292F, 0xCF222E, 0x116329, 0x4D2D00, 0x0969DA, 0x8250DF, 0x1B7C83, 0x6E7781,
        0x57606A, 0xA40E26, 0x1A7F37, 0x633C01, 0x218BFF, 0xA475F9, 0x3192AA, 0x8C959F,
    ])

    /// The bundled icon, as `AppIcon.icon/icon.json` in the repo (the source
    /// Xcode compiles) declares it: the background fill, and the fill of each
    /// layer that draws (a solid color, or a gradient's top and bottom), in IconRendering's order: groups bottom to top,
    /// the reverse of the file's `groups`, and in each group its layers in the
    /// reverse of the file's `layers`. A layer with no fill of its own (the
    /// icon's glass layer over its artwork) is nil. A group with no visible
    /// layer drops out of the compiled icon, so it drops out here too.
    private typealias Fill = (top: Color, bottom: Color?)

    private static let bundled: (background: Color?, groups: [[Fill?]]) = {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent() // App
            .deletingLastPathComponent() // MactermTests
            .deletingLastPathComponent() // repo root
            .appendingPathComponent("Macterm/AppIcon.icon/icon.json")
        let data = (try? Data(contentsOf: url)) ?? Data()
        let document = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] ?? [:]
        func color(_ text: String?) -> Color? {
            let parts = text?.split(separator: ":").last?.split(separator: ",").compactMap { Double($0) } ?? []
            return parts.count >= 3 ? Color(red: parts[0], green: parts[1], blue: parts[2]) : nil
        }
        func fill(_ value: Any?) -> Fill? {
            let fill = value as? [String: Any]
            if let solid = color(fill?["solid"] as? String) { return (solid, nil) }
            let stops = (fill?["linear-gradient"] as? [String] ?? []).compactMap(color)
            return stops.count == 2 ? (stops[0], stops[1]) : nil
        }
        let groups: [[Fill?]] = (document["groups"] as? [[String: Any]] ?? []).reversed().compactMap { group in
            let layers = (group["layers"] as? [[String: Any]] ?? []).filter { $0["hidden"] as? Bool != true }
            guard group["hidden"] as? Bool != true, !layers.isEmpty else { return nil }
            return layers.reversed().map { fill($0["fill"]) }
        }
        return (fill(document["fill"])?.top, groups)
    }()

    private static func close(_ a: Color, _ b: Color) -> Bool {
        abs(a.red - b.red) < 1.5 / 255 && abs(a.green - b.green) < 1.5 / 255 && abs(a.blue - b.blue) < 1.5 / 255
    }

    // MARK: - Paint

    /// The rule and the design agree: in the theme the icon is drawn in, the
    /// adaptive icon is the bundled icon. The icon's one group keeps its
    /// artwork's bundled fills, so the paint carries no layer fill and no
    /// accent. Only the background is the theme's: in eyesclosed that is the
    /// icon's own fill. A redesign that changes the number of groups, or the
    /// icon's background fill, fails here until `paint(for:)` follows.
    @Test
    func eyesclosedPaintsTheBundledIconsOwnColors() throws {
        let paint = try #require(AdaptiveIcon.paint(for: Self.eyesclosed))
        let groups = Self.bundled.groups
        #expect(groups.count == paint.layers.count, "AppIcon.icon draws \(groups.count) groups")
        #expect(paint.layers.allSatisfy { $0 == nil }, "the icon's groups keep their bundled fills")
        #expect(paint.accents.isEmpty, "the icon's groups keep their bundled fills")
        let background = try #require(Self.bundled.background)
        #expect(Self.close(paint.backgroundTop, background), "painted \(paint.backgroundTop), bundled \(background)")
        #expect(paint.backgroundBottom == paint.backgroundTop, "the icon's background is flat")
        // eyesclosed's background is the icon's own fill.
        #expect(Self.close(paint.backgroundTop, Self.hex(0x111214)))
    }

    /// Every theme paints only its own background, behind the icon's glass:
    /// the artwork keeps its bundled fills, and the theme shows through the
    /// group's glass. A light theme is no exception: its white background is
    /// the backdrop.
    @Test
    func everyThemePaintsItsBackgroundBehindTheArtwork() throws {
        for theme in [Self.eyesclosed, Self.rosePine, Self.gruvboxDark, Self.gitHubLight] {
            let paint = try #require(AdaptiveIcon.paint(for: theme))
            #expect(paint.backgroundTop == theme.background)
            #expect(paint.backgroundBottom == theme.background)
            #expect(paint.layers.allSatisfy { $0 == nil })
            #expect(paint.accents.isEmpty)
        }
    }

    /// With no palette the theme cannot be read, and there is no paint. A
    /// flat palette is no obstacle: the paint is only the background.
    @Test
    func aThemeWithNoPalettePaintsNothing() {
        #expect(AdaptiveIcon.paint(for: AdaptiveIcon.ThemeColors(background: Self.hex(0), palette: [])) == nil)
        let flat = AdaptiveIcon.ThemeColors(background: Self.hex(0x808080), palette: Array(repeating: Self.hex(0x808080), count: 16))
        #expect(AdaptiveIcon.paint(for: flat)?.backgroundTop == Self.hex(0x808080))
    }

    // MARK: - Icon style

    @Test
    func theRegularStyleFollowsTheSystemOrItsOwnSide() {
        #expect(AdaptiveIcon.appearance(iconStyle: nil, systemScheme: .dark) == .dark)
        #expect(AdaptiveIcon.appearance(iconStyle: nil, systemScheme: .light) == .light)
        #expect(AdaptiveIcon.appearance(iconStyle: "Regular", systemScheme: .dark) == .dark)
        #expect(AdaptiveIcon.appearance(iconStyle: "RegularAutomatic", systemScheme: .light) == .light)
        #expect(AdaptiveIcon.appearance(iconStyle: "RegularDark", systemScheme: .light) == .dark)
        #expect(AdaptiveIcon.appearance(iconStyle: "RegularLight", systemScheme: .dark) == .light)
    }

    /// The system draws the bundled icon in these styles itself.
    @Test
    func clearTintedAndUnknownStylesStepAside() {
        for style in ["Clear", "ClearDark", "ClearAutomatic", "Tinted", "TintedLight", "TintedAutomatic", "Something New"] {
            #expect(AdaptiveIcon.appearance(iconStyle: style, systemScheme: .dark) == nil, "\(style)")
        }
    }

    // MARK: - Decision

    @Test
    func theAdaptiveIconNeedsTheSettingSupportAndARegularIconStyle() {
        func decide(
            enabled: Bool = true,
            supported: Bool = true,
            style: String? = nil
        ) -> AdaptiveIcon.Decision {
            AdaptiveIcon.decide(
                enabled: enabled,
                supported: supported,
                iconStyle: style,
                systemScheme: { .dark }
            )
        }
        #expect(decide() == .adaptive(.dark))
        #expect(decide(enabled: false) == .bundled(.disabled))
        #expect(decide(supported: false) == .bundled(.unavailable))
        #expect(decide(style: "TintedDark") == .bundled(.iconStyle))
    }

    // MARK: - Preview

    /// Both sides show where the system draws both and the app can read the
    /// colors of both. Otherwise only the side that the Dock shows.
    @Test
    func thePreviewShowsBothSidesOnlyWhereTheSystemDrawsBoth() {
        for style in [nil, "Regular", "RegularAutomatic"] {
            #expect(AdaptiveIcon.previewAppearances(shown: .dark, iconStyle: style) == [.light, .dark])
        }
        #expect(AdaptiveIcon.previewAppearances(shown: .light, iconStyle: "RegularLight") == [.light])
        #expect(AdaptiveIcon.previewAppearances(shown: .dark, iconStyle: "RegularDark") == [.dark])
        #expect(AdaptiveIcon.previewAppearances(shown: .dark, iconStyle: "Something New") == [.dark])
    }

    @Test
    func theColorsOfAResolvedConfigPaintTheIcon() throws {
        typealias RGB = GhosttyApp.ResolvedColors.RGB
        var palette = [RGB?](repeating: RGB(r: 0, g: 0, b: 0), count: 256)
        palette[3] = RGB(r: 255, g: 0, b: 51)
        let resolved = GhosttyApp.ResolvedColors(background: RGB(r: 0, g: 255, b: 0), foreground: nil, palette: palette)
        let colors = try #require(AdaptiveIcon.ThemeColors(resolved))
        #expect(colors.background == .init(red: 0, green: 1, blue: 0))
        #expect(colors.palette.count == 16)
        #expect(colors.palette[3] == .init(red: 1, green: 0, blue: 0.2))

        var noPalette = resolved
        noPalette.palette[15] = nil
        #expect(AdaptiveIcon.ThemeColors(noPalette) == nil)
        var noBackground = resolved
        noBackground.background = nil
        #expect(AdaptiveIcon.ThemeColors(noBackground) == nil)
        // Only the first sixteen entries count.
        var noHighEntry = resolved
        noHighEntry.palette[16] = nil
        #expect(AdaptiveIcon.ThemeColors(noHighEntry) != nil)
    }

    /// The controller reads the system scheme from `GhosttyApp.shared`. With
    /// the adaptive icon off, `decide` must not ask for it, so that a test
    /// that flips the setting never starts libghostty.
    @Test
    func theSystemSchemeIsReadOnlyForAnAdaptiveIcon() {
        var reads = 0
        let scheme: () -> ThemeResolver.Scheme = {
            reads += 1
            return .dark
        }
        _ = AdaptiveIcon.decide(enabled: false, supported: true, iconStyle: nil, systemScheme: scheme)
        _ = AdaptiveIcon.decide(enabled: true, supported: false, iconStyle: nil, systemScheme: scheme)
        #expect(reads == 0)
        #expect(AdaptiveIcon.decide(enabled: true, supported: true, iconStyle: nil, systemScheme: scheme) == .adaptive(.dark))
        #expect(reads == 1)
    }

    /// Tests never start the helper on their own.
    @Test
    func runsAreNotSupported() {
        #expect(!AdaptiveIcon.isSupported)
    }
}
