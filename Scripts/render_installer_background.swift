#!/usr/bin/env swift

import AppKit
import ImageIO
import UniformTypeIdentifiers

private struct RenderError: LocalizedError {
    var errorDescription: String?

    init(_ message: String) {
        errorDescription = message
    }
}

private func render(to output: URL, version: String, minimumMacOS: String) throws {
    let source = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent()
        .deletingLastPathComponent()
        .appendingPathComponent("Resources/Installer/background.svg")
    let template = try String(contentsOf: source, encoding: .utf8)
    let svg = template
        .replacingOccurrences(of: "{{VERSION}}", with: version)
        .replacingOccurrences(of: "{{MIN_MACOS}}", with: minimumMacOS)

    let pointWidth = 680
    let pointHeight = 440
    let scale = 2

    guard let artwork = NSImage(data: Data(svg.utf8)),
          artwork.size == NSSize(width: pointWidth, height: pointHeight) else {
        throw RenderError("Expected a \(pointWidth)×\(pointHeight) point SVG at \(source.path)")
    }

    let width = pointWidth * scale
    let height = pointHeight * scale
    guard let colorSpace = CGColorSpace(name: CGColorSpace.sRGB),
          let context = CGContext(
              data: nil,
              width: width,
              height: height,
              bitsPerComponent: 8,
              bytesPerRow: 0,
              space: colorSpace,
              bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
          ) else {
        throw RenderError("Could not allocate the installer bitmap")
    }

    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
    artwork.draw(
        in: NSRect(x: 0, y: 0, width: width, height: height),
        from: .zero,
        operation: .copy,
        fraction: 1,
        respectFlipped: false,
        hints: nil
    )
    NSGraphicsContext.restoreGraphicsState()

    let data = NSMutableData()
    guard let image = context.makeImage(),
          let destination = CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil) else {
        throw RenderError("Could not create the installer PNG")
    }

    let dpi = 72 * scale
    let properties = [kCGImagePropertyDPIWidth: dpi, kCGImagePropertyDPIHeight: dpi]
    CGImageDestinationAddImage(destination, image, properties as CFDictionary)
    guard CGImageDestinationFinalize(destination) else {
        throw RenderError("Could not encode the installer PNG")
    }
    try data.write(to: output, options: .atomic)
}

do {
    let arguments = CommandLine.arguments
    guard arguments.count == 4 else {
        throw RenderError("Usage: swift Scripts/render_installer_background.swift <output.png> <version> <min-macos>")
    }

    let version = arguments[2]
    let minimumMacOS = arguments[3]
    let versionPattern = try Regex("[0-9]+(?:\\.[0-9]+){1,2}(?:-[A-Za-z0-9.-]+)?(?:\\+[A-Za-z0-9.-]+)?")
    let macOSPattern = try Regex("[0-9]+(?:\\.[0-9]+){0,2}")
    guard version.wholeMatch(of: versionPattern) != nil,
          minimumMacOS.wholeMatch(of: macOSPattern) != nil else {
        throw RenderError("Expected a release version and numeric minimum macOS version")
    }

    try render(to: URL(fileURLWithPath: arguments[1]), version: version, minimumMacOS: minimumMacOS)
} catch {
    FileHandle.standardError.write(Data("error: \(error.localizedDescription)\n".utf8))
    exit(EXIT_FAILURE)
}
