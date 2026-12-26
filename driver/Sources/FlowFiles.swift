import Photos
import UIKit

/// Pictures a flow writes, compares or adds to the photo library. Paths are inside the folder shown in the Files app.
@MainActor
enum FlowFiles {
    static let folder = URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Documents").standardizedFileURL

    static func url(_ path: String) throws -> URL {
        let url = folder.appendingPathComponent(path.hasSuffix(".png") ? path : path + ".png").standardizedFileURL
        guard url.path.hasPrefix(folder.path + "/") else { throw PhoneError("Der Pfad liegt außerhalb des Flow-Ordners: \(path)") }
        return url
    }

    static func saveScreenshot(_ path: String, crop: CGRect?) throws {
        let target = try url(path)
        guard let data = try picture(crop).pngData() else { throw PhoneError("Screenshot fehlgeschlagen") }
        try FileManager.default.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: target)
    }

    static func compareScreenshot(_ path: String, crop: CGRect?, threshold: Double) throws {
        guard let old = UIImage(contentsOfFile: try url(path).path) else {
            throw PhoneError("Vergleichsbild fehlt: \(path). Erstelle es zuerst mit takeScreenshot.")
        }
        let equal = try similarity(old, picture(crop))
        guard equal >= threshold else { throw PhoneError(String(format: "Bild stimmt nur zu %.1f %% überein, nötig sind %.1f %%", equal, threshold)) }
    }

    /// Percentage of equal pixels; small differences in color do not count.
    static func similarity(_ a: UIImage, _ b: UIImage) throws -> Double {
        guard let a = a.cgImage, let b = b.cgImage, a.width == b.width, a.height == b.height else { throw PhoneError("Die Bilder sind verschieden groß") }
        func bytes(_ image: CGImage) -> [UInt8] {
            var data = [UInt8](repeating: 0, count: image.width * image.height * 4)
            CGContext(data: &data, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: image.width * 4,
                      space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)?
                .draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
            return data
        }
        let (x, y) = (bytes(a), bytes(b))
        let equal = stride(from: 0, to: x.count, by: 4).filter { i in (0..<3).allSatisfy { abs(Int(x[i + $0]) - Int(y[i + $0])) <= 25 } }.count
        return Double(equal) * 400 / Double(x.count)
    }

    private static func picture(_ crop: CGRect?) throws -> UIImage {
        let image = Phone.render(try Phone.size())
        guard let crop else { return image }
        guard let part = image.cgImage?.cropping(to: crop.integral) else { throw PhoneError("Ausschnitt liegt außerhalb des Bildschirms") }
        return UIImage(cgImage: part)
    }

    static func addMedia(_ paths: [String]) async throws {
        guard !paths.isEmpty else { throw PhoneError("files fehlt") }
        let files = try paths.map { path -> URL in
            let url = URL(fileURLWithPath: path).standardizedFileURL
            guard url.path.hasPrefix(folder.path + "/") else {
                throw PhoneError("Der Pfad liegt außerhalb des Flow-Ordners: \(path)")
            }
            return url
        }
        for file in files where !FileManager.default.fileExists(atPath: file.path) { throw PhoneError("Datei fehlt: \(file.lastPathComponent)") }
        guard await PHPhotoLibrary.requestAuthorization(for: .addOnly) == .authorized else { throw PhoneError("Erlaube Tap Runner den Zugriff auf Fotos") }
        try await PHPhotoLibrary.shared().performChanges {
            for file in files {
                let video = ["mp4", "mov", "m4v"].contains(file.pathExtension.lowercased())
                PHAssetCreationRequest.forAsset().addResource(with: video ? .video : .photo, fileURL: file, options: nil)
            }
        }
    }
}
