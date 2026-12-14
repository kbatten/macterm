// Draws Macterm's document icon: the page that Finder shows for a file that
// opens with Macterm by default (`CFBundleTypeIconFile` in Info.plist).
//
// The page is the app icon's artwork, in the page's shape, under one glass
// pane: the dark mosaic and the chevron of `Macterm/AppIcon.icon`, on the
// icon's own background fill. The page outline follows the system's generic
// document (`NSWorkspace.icon(for:)` at 1024 px, measured on macOS 27).
//
// The page is real Liquid Glass. The script compiles its own copy of the icon
// with `actool`, asks `macterm-icon-renderer` (the adaptive icon's helper) to
// draw that copy in real glass, and lays the page's region of the render over
// the page. The request paints no layer fill, so each group keeps its own
// artwork.
//
// Usage: swift scripts/document-icon/render.swift <AppIcon.icon> <macterm-icon-renderer> <out.iconset>

import AppKit
import Foundation

let arguments = CommandLine.arguments
guard arguments.count == 4 else {
    FileHandle.standardError.write(Data("usage: render.swift <AppIcon.icon> <macterm-icon-renderer> <out.iconset>\n".utf8))
    exit(2)
}
let iconURL = URL(fileURLWithPath: arguments[1])
let helperURL = URL(fileURLWithPath: arguments[2])
let outURL = URL(fileURLWithPath: arguments[3])

func fail(_ message: String) -> Never {
    FileHandle.standardError.write(Data("render.swift: \(message)\n".utf8))
    exit(1)
}

// MARK: - The app icon's source

struct IconFile: Decodable {
    struct Fill: Decodable {
        var solid: String?
    }

    struct Position: Decodable {
        var scale: Double
        var translationInPoints: [Double]
        enum CodingKeys: String, CodingKey {
            case scale
            case translationInPoints = "translation-in-points"
        }
    }

    struct Layer: Decodable {
        /// A glass layer over the artwork has no fill of its own.
        var fill: Fill?
        var imageName: String
        var name: String
        var position: Position
        enum CodingKeys: String, CodingKey {
            case fill
            case imageName = "image-name"
            case name
            case position
        }
    }

    struct Group: Decodable {
        var layers: [Layer]
    }

    var fill: Fill
    var groups: [Group]
}

let p3 = CGColorSpace(name: CGColorSpace.displayP3)!
let sRGB = CGColorSpace(name: CGColorSpace.sRGB)!

/// `srgb:r,g,b,a` or `display-p3:r,g,b,a`, as Icon Composer writes it.
func color(_ text: String) -> CGColor {
    let parts = text.split(separator: ":", maxSplits: 1)
    let space = parts[0] == "display-p3" ? p3 : sRGB
    let components = parts[1].split(separator: ",").map { CGFloat(Double($0)!) }
    return CGColor(colorSpace: space, components: components)!
}

let icon = try JSONDecoder().decode(IconFile.self, from: Data(contentsOf: iconURL.appendingPathComponent("icon.json")))

/// The page's color: the fill of the icon itself, the color that the adaptive
/// icon paints behind the artwork for the eyesclosed theme.
guard let solid = icon.fill.solid else {
    fail("expected a solid top-level fill in icon.json")
}
let background = color(solid)

/// The icon canvas is 1024 pt.
let iconCanvas = 1024.0
// MARK: - The page, on a 1024 canvas, y down

let page = CGRect(x: 168, y: 58, width: 688, height: 908)
/// The page's corners, and the two corners where the page meets the fold,
/// measured on the system's generic document at 1024 px: its corners fit a
/// 28 pt circle, and the fold's ends a 60 pt one, which makes the fold soft.
let cornerRadius = 28.0
let foldCornerRadius = 60.0
/// The fold starts on the top edge at `foldX` and ends on the right edge at
/// `foldY`: a 45° cut, as on the system's page.
let foldX = 604.0
let foldY = page.minY + (page.maxX - foldX)
/// The flap's inner corner: the corner of the flap away from the fold.
let foldRadius = 28.0

/// The region of the app icon's canvas that becomes the page: the page's
/// shape, in the middle of the canvas, inside the icon's body (824 of 1024
/// px), so that the crop touches no edge of the render.
let regionHeight = 800.0
let region = CGRect(
    x: iconCanvas / 2 - regionHeight * page.width / page.height / 2, y: (iconCanvas - regionHeight) / 2,
    width: regionHeight * page.width / page.height, height: regionHeight
)

/// `color` moved `amount` of the way to `target`, in Display P3. An amount
/// outside 0…1 extrapolates.
func blend(_ color: CGColor, toward target: CGColor, by amount: Double) -> CGColor {
    let from = color.converted(to: p3, intent: .defaultIntent, options: nil)!.components!
    let to = target.converted(to: p3, intent: .defaultIntent, options: nil)!.components!
    let mixed: [CGFloat] = (0 ..< 3).map { from[$0] + (to[$0] - from[$0]) * amount } + [1]
    return CGColor(colorSpace: p3, components: mixed)!
}

// MARK: - The glass page

/// The render's edge, in pixels. The page's region comes out about 1290 px
/// high, more than the 908 px of the largest document icon.
let renderPixels = 2048

func requestColor(_ color: CGColor) -> [String: Double] {
    let components = color.converted(to: sRGB, intent: .defaultIntent, options: nil)!.components!
    return ["red": components[0], "green": components[1], "blue": components[2]]
}

/// Compiles a copy of the icon, as Xcode compiles the app's, and returns the
/// path of the catalog.
func compileCatalog() -> String {
    let work = FileManager.default.temporaryDirectory.appendingPathComponent("document-icon-\(getpid())")
    try? FileManager.default.removeItem(at: work)
    let copy = work.appendingPathComponent("AppIcon.icon")
    do {
        try FileManager.default.createDirectory(at: work, withIntermediateDirectories: true)
        try FileManager.default.copyItem(at: iconURL, to: copy)
    } catch {
        fail("cannot copy the icon: \(error)")
    }
    let actool = Process()
    actool.executableURL = URL(fileURLWithPath: "/usr/bin/xcrun")
    actool.arguments = [
        "actool", copy.path, "--compile", work.path, "--platform", "macosx",
        "--minimum-deployment-target", "14.0", "--app-icon", "AppIcon",
        "--output-partial-info-plist", work.appendingPathComponent("partial.plist").path,
    ]
    actool.standardOutput = FileHandle.nullDevice
    do { try actool.run() } catch { fail("cannot run actool: \(error)") }
    actool.waitUntilExit()
    let catalog = work.appendingPathComponent("Assets.car")
    guard actool.terminationStatus == 0, FileManager.default.fileExists(atPath: catalog.path) else {
        fail("actool could not compile the icon")
    }
    return catalog.path
}

let catalogPath = compileCatalog()

/// The copy of the icon in real glass, from the helper, on the page's background.
func renderGlassIcon() -> CGImage {
    let request: [String: Any] = [
        "catalogPath": catalogPath,
        "iconName": "AppIcon",
        "appearance": "dark",
        "backgroundTop": requestColor(background),
        "backgroundBottom": requestColor(background),
        // Bottom to top, as `AdaptiveIconRequest.layers`: the reverse of
        // `groups`. Each group keeps its own fills, its artwork: the page is
        // the artwork itself.
        "layers": icon.groups.reversed().map { _ in NSNull() as Any },
        "pixels": renderPixels,
    ]
    let process = Process()
    process.executableURL = helperURL
    process.arguments = [String(decoding: try! JSONSerialization.data(withJSONObject: request), as: UTF8.self)]
    let output = Pipe()
    process.standardOutput = output
    do { try process.run() } catch { fail("cannot run \(helperURL.path): \(error)") }
    let data = output.fileHandleForReading.readDataToEndOfFile()
    process.waitUntilExit()
    guard process.terminationStatus == 0,
          let source = CGImageSourceCreateWithData(data as CFData, nil),
          let image = CGImageSourceCreateImageAtIndex(source, 0, nil)
    else { fail("macterm-icon-renderer exited \(process.terminationStatus)") }
    return image
}

/// The page's region of the render: the whole page, in glass.
let glassPage: CGImage = {
    let render = renderGlassIcon()
    // Where the helper puts the body: `IconCanvas` in IconRenderer/main.swift.
    let canvas = Double(renderPixels)
    let body = (canvas * 824 / 1024).rounded()
    let inset = ((canvas - body) / 2).rounded()
    let unit = body / iconCanvas
    let pixelRegion = CGRect(
        x: inset + region.minX * unit, y: inset + region.minY * unit,
        width: region.width * unit, height: region.height * unit
    ).integral
    guard let crop = render.cropping(to: pixelRegion) else { fail("cannot crop the render") }
    return crop
}()

// MARK: - Drawing

func pagePath() -> CGPath {
    let path = CGMutablePath()
    path.move(to: CGPoint(x: page.minX, y: page.midY))
    path.addArc(tangent1End: CGPoint(x: page.minX, y: page.minY), tangent2End: CGPoint(x: foldX, y: page.minY), radius: cornerRadius)
    path.addArc(tangent1End: CGPoint(x: foldX, y: page.minY), tangent2End: CGPoint(x: page.maxX, y: foldY), radius: foldCornerRadius)
    path.addArc(tangent1End: CGPoint(x: page.maxX, y: foldY), tangent2End: CGPoint(x: page.maxX, y: page.maxY), radius: foldCornerRadius)
    path.addArc(tangent1End: CGPoint(x: page.maxX, y: page.maxY), tangent2End: CGPoint(x: page.minX, y: page.maxY), radius: cornerRadius)
    path.addArc(tangent1End: CGPoint(x: page.minX, y: page.maxY), tangent2End: CGPoint(x: page.minX, y: page.minY), radius: cornerRadius)
    path.closeSubpath()
    return path
}

/// The folded-over corner: the triangle that the cut removed, flipped onto the
/// page. Its two sharp tips are the ends of the fold, on the page's edge, so
/// the flap stays joined to the page along the fold. Rounding a 45° tip cuts it
/// far back and leaves the flap floating; the page's own rounded cut corners
/// round the tips instead, because the flap is drawn clipped to the page.
func flapPath() -> CGPath {
    let path = CGMutablePath()
    path.move(to: CGPoint(x: foldX, y: page.minY))
    path.addArc(tangent1End: CGPoint(x: foldX, y: foldY), tangent2End: CGPoint(x: page.maxX, y: foldY), radius: foldRadius)
    path.addLine(to: CGPoint(x: page.maxX, y: foldY))
    path.closeSubpath()
    return path
}

func render(pixels: Int) -> CGImage {
    let context = CGContext(
        data: nil, width: pixels, height: pixels, bitsPerComponent: 8, bytesPerRow: 0,
        space: p3, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    )!
    let unit = Double(pixels) / iconCanvas
    // y down, in canvas points. Shadow offsets and blurs stay in device
    // pixels, and a device y offset that is negative moves a shadow down.
    context.translateBy(x: 0, y: CGFloat(pixels))
    context.scaleBy(x: unit, y: -unit)
    context.interpolationQuality = .high

    // The page and its drop shadow.
    context.saveGState()
    context.setShadow(offset: CGSize(width: 0, height: -8 * unit), blur: 24 * unit, color: CGColor(gray: 0, alpha: 0.35))
    context.addPath(pagePath())
    context.setFillColor(background)
    context.fillPath()
    context.restoreGState()

    context.saveGState()
    context.addPath(pagePath())
    context.clip()

    // The glass page. The image is y down; draw it flipped back.
    context.saveGState()
    context.translateBy(x: 0, y: page.maxY + page.minY)
    context.scaleBy(x: 1, y: -1)
    context.draw(glassPage, in: page)
    context.restoreGState()

    // The fold casts its shadow onto the page.
    context.saveGState()
    // Down and to the left, soft, as on the system's page.
    context.setShadow(offset: CGSize(width: -6 * unit, height: -14 * unit), blur: 44 * unit, color: CGColor(gray: 0, alpha: 0.6))
    context.addPath(flapPath())
    context.setFillColor(background)
    context.fillPath()
    context.restoreGState()
    context.restoreGState()

    // The flap: lighter than the page. As on the system's page, it is darkest
    // along the fold and brightest at its inner corner.
    context.saveGState()
    context.addPath(pagePath())
    context.clip()
    context.addPath(flapPath())
    context.clip()
    let white = CGColor(gray: 1, alpha: 1)
    context.drawLinearGradient(
        CGGradient(colorsSpace: p3, colors: [
            blend(background, toward: white, by: 0.04),
            blend(background, toward: white, by: 0.16),
        ] as CFArray, locations: [0, 1])!,
        start: CGPoint(x: (foldX + page.maxX) / 2, y: (page.minY + foldY) / 2),
        end: CGPoint(x: foldX, y: foldY), options: [.drawsBeforeStartLocation, .drawsAfterEndLocation]
    )
    context.restoreGState()

    // A rim, so that the page keeps its edge on a dark window: light at the
    // top, as glass catches the light, and fading down the sides.
    context.saveGState()
    context.addPath(pagePath())
    context.clip()
    context.addPath(pagePath())
    context.setLineWidth(max(3, 1.5 / unit))
    context.replacePathWithStrokedPath()
    context.clip()
    context.drawLinearGradient(
        CGGradient(colorsSpace: p3, colors: [
            CGColor(gray: 1, alpha: 0.28),
            CGColor(gray: 1, alpha: 0.08),
            CGColor(gray: 1, alpha: 0.12),
        ] as CFArray, locations: [0, 0.5, 1])!,
        start: CGPoint(x: 0, y: page.minY), end: CGPoint(x: 0, y: page.maxY), options: []
    )
    context.restoreGState()

    return context.makeImage()!
}

// MARK: - The iconset

try? FileManager.default.removeItem(at: outURL)
try FileManager.default.createDirectory(at: outURL, withIntermediateDirectories: true)
for points in [16, 32, 128, 256, 512] {
    for factor in [1, 2] {
        let name = factor == 1 ? "icon_\(points)x\(points).png" : "icon_\(points)x\(points)@2x.png"
        let destination = CGImageDestinationCreateWithURL(
            outURL.appendingPathComponent(name) as CFURL, "public.png" as CFString, 1, nil
        )!
        CGImageDestinationAddImage(destination, render(pixels: points * factor), nil)
        guard CGImageDestinationFinalize(destination) else { fail("cannot write \(name)") }
    }
}
