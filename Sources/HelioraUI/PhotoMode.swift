import CoreGraphics
import Foundation
import HelioraCore
import ImageIO
import SwiftUI
import UniformTypeIdentifiers

public enum PhotoAspectRatio: String, CaseIterable, Codable, Identifiable, Sendable {
    case fullFrame
    case cinemascope239

    public var id: String { rawValue }
    public var title: String {
        switch self {
        case .fullFrame: return "Full Frame"
        case .cinemascope239: return "2.39:1"
        }
    }

    /// Target width/height ratio (nil means full viewport frame).
    public var ratio: Double? {
        switch self {
        case .fullFrame: return nil
        case .cinemascope239: return 2.39
        }
    }
}

/// Photo mode state. In co-op, freezes only the local camera without pausing other players.
public struct PhotoModeState: Equatable, Sendable {
    public var isActive: Bool = false
    public var fieldOfView: Double = 52.0
    public var hideHUD: Bool = false
    public var aspectRatio: PhotoAspectRatio = .fullFrame
    public var highQualityExport: Bool = false
    public var localCameraFrozenOnly: Bool = false
    public var lastSavedFilename: String? = nil

    public init() {}

    public mutating func enter(isCoopConnected: Bool, isHighTier: Bool) {
        isActive = true
        localCameraFrozenOnly = isCoopConnected
        highQualityExport = isHighTier
        hideHUD = false
        lastSavedFilename = nil
    }

    public mutating func exit() {
        isActive = false
        hideHUD = false
        localCameraFrozenOnly = false
    }
}

/// Clean local PNG exporter for Photo Mode: strips EXIF/GPS/private metadata and never overwrites existing files.
public enum PhotoExporter {
    public static func cropIfNeeded(_ image: CGImage, aspect: PhotoAspectRatio) -> CGImage {
        guard let targetRatio = aspect.ratio else { return image }
        let w = Double(image.width), h = Double(image.height)
        guard w > 0, h > 0 else { return image }
        let currentRatio = w / h
        if abs(currentRatio - targetRatio) < 0.01 { return image }
        let rect: CGRect
        if currentRatio < targetRatio {
            let newH = max(2, (w / targetRatio).rounded())
            let y = ((h - newH) / 2).rounded()
            rect = CGRect(x: 0, y: y, width: w, height: newH)
        } else {
            let newW = max(2, (h * targetRatio).rounded())
            let x = ((w - newW) / 2).rounded()
            rect = CGRect(x: x, y: 0, width: newW, height: h)
        }
        return image.cropping(to: rect) ?? image
    }

    /// Writes a clean PNG with zero EXIF/GPS/TIFF/user metadata to a unique non-existing filename.
    @discardableResult
    public static func exportCleanPNG(
        _ image: CGImage,
        aspect: PhotoAspectRatio,
        to directory: URL,
        prefix: String = "Heliora-Photo"
    ) throws -> URL {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let cropped = cropIfNeeded(image, aspect: aspect)
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        formatter.dateFormat = "yyyyMMdd-HHmmss"
        let stamp = formatter.string(from: Date())
        var candidate = directory.appendingPathComponent("\(prefix)-\(stamp).png")
        var suffix = 1
        while FileManager.default.fileExists(atPath: candidate.path) {
            candidate = directory.appendingPathComponent("\(prefix)-\(stamp)-\(suffix).png")
            suffix += 1
        }
        guard let dest = CGImageDestinationCreateWithURL(candidate as CFURL, UTType.png.identifier as CFString, 1, nil) else {
            throw NSError(domain: "HelioraPhoto", code: 1, userInfo: [NSLocalizedDescriptionKey: "Cannot create PNG destination"])
        }
        // Only neutral DPI properties; no EXIF, GPS, TIFF, IPTC, or host metadata.
        let cleanProps: [CFString: Any] = [
            kCGImagePropertyDPIWidth: 144,
            kCGImagePropertyDPIHeight: 144
        ]
        CGImageDestinationAddImage(dest, cropped, cleanProps as CFDictionary)
        guard CGImageDestinationFinalize(dest) else {
            throw NSError(domain: "HelioraPhoto", code: 2, userInfo: [NSLocalizedDescriptionKey: "Failed to finalize PNG"])
        }
        return candidate
    }
}

struct PhotoModePanel: View {
    @ObservedObject var model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Label("Photo Mode", systemImage: "camera.aperture")
                    .font(.system(size: 13, weight: .semibold))
                Spacer()
                if model.photoMode.localCameraFrozenOnly {
                    Text("Co-op: local camera frozen")
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(Theme.gold)
                }
                Button("Done") { model.exitPhotoMode() }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
            }
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(String(format: "Field of view: %.0f°", model.photoMode.fieldOfView))
                        .font(.system(size: 11.5))
                        .monospacedDigit()
                    if model.isStill {
                        StillSlider(value: (model.photoMode.fieldOfView - 25) / 65)
                    } else {
                        Slider(value: $model.photoMode.fieldOfView, in: 25...90).controlSize(.small)
                    }
                }.frame(width: 190)

                Choice(
                    options: PhotoAspectRatio.allCases.map { ($0, $0.title) },
                    selection: $model.photoMode.aspectRatio
                )

                if model.activeQualityProfile.tier == .high {
                    Toggle("28-step export", isOn: $model.photoMode.highQualityExport)
                        .toggleStyle(.checkbox)
                        .font(.system(size: 11.5))
                        .fixedSize()
                }
                Spacer(minLength: 0)
            }
            HStack(spacing: 10) {
                Button {
                    model.photoMode.hideHUD.toggle()
                } label: {
                    Label(model.photoMode.hideHUD ? "Show HUD" : "Hide HUD", systemImage: model.photoMode.hideHUD ? "eye" : "eye.slash")
                        .font(.system(size: 11.5, weight: .medium))
                        .fixedSize()
                }
                .buttonStyle(.bordered)
                .controlSize(.small)

                Spacer(minLength: 4)

                Button {
                    model.savePhotoPostcard()
                } label: {
                    Label("Save Postcard", systemImage: "rectangle.stack.badge.plus")
                        .font(.system(size: 11.5, weight: .medium))
                        .fixedSize()
                }
                .buttonStyle(.bordered)
                .controlSize(.small)

                Button {
                    model.exportPhotoPNG()
                } label: {
                    Label("Save Clean PNG", systemImage: "square.and.arrow.down")
                        .font(.system(size: 11.5, weight: .semibold))
                        .fixedSize()
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
            }
            if let saved = model.photoMode.lastSavedFilename {
                Text("Saved locally (metadata stripped): \(saved)")
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.green)
            }
        }
        .padding(12)
        .hudCard()
    }
}
