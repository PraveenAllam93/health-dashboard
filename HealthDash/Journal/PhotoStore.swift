import CoreML
import Foundation
import ImageIO
import UIKit
import UniformTypeIdentifiers
import Vision

/// Meal photos and health documents, kept beside the journal and encrypted by iOS while the phone is locked.
struct PhotoStore {
    static let shared = PhotoStore(folder: URL.applicationSupportDirectory.appending(path: "Journal/Photos", directoryHint: .isDirectory))
    static let documents = PhotoStore(folder: URL.applicationSupportDirectory.appending(path: "Journal/Documents", directoryHint: .isDirectory),
                                      ext: "pdf", backupFolder: "Health Dash Documents")
    /// Files added while looking at demo data never mix with yours.
    static let demoDocuments = PhotoStore(folder: URL.temporaryDirectory.appending(path: "Demo Documents", directoryHint: .isDirectory), ext: "pdf")
    let folder: URL
    var ext = "jpg"
    var backupFolder = "Health Dash Photos"

    func url(_ id: UUID) -> URL { folder.appending(path: "\(id.uuidString).\(ext)") }
    func load(_ id: UUID) -> Data? { try? Data(contentsOf: url(id)) }
    func exists(_ id: UUID) -> Bool { FileManager.default.fileExists(atPath: url(id).path) }
    func delete(_ id: UUID) { try? FileManager.default.removeItem(at: url(id)) }

    func save(_ data: Data, id: UUID) throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try data.write(to: url(id), options: [.atomic, .completeFileProtectionUnlessOpen])
    }
}

enum PhotoTools {
    enum Problem: LocalizedError {
        case unreadable, faceCheck
        var errorDescription: String? {
            switch self {
            case .unreadable: "That photo couldn't be read. Try another one."
            case .faceCheck: "The photo couldn't be cleared of faces, so nothing was sent. Retake it with only the food in view."
            }
        }
    }

    static let maxSide = 1024
    static let targetBytes = 150_000

    /// Small enough to keep thousands, clear enough to recognise a meal.
    /// Redrawing also drops everything hidden in the file, such as location and camera details.
    static func shrink(_ data: Data, maxSide: Int = maxSide, targetBytes: Int = targetBytes, qualities: [Double] = [0.5, 0.35, 0.2]) throws -> Data {
        let options: [CFString: Any] = [kCGImageSourceCreateThumbnailFromImageAlways: true,
                                        kCGImageSourceCreateThumbnailWithTransform: true,
                                        kCGImageSourceThumbnailMaxPixelSize: maxSide]
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { throw Problem.unreadable }
        var best: Data?
        for quality in qualities {
            best = jpeg(image, quality: quality)
            if let best, best.count <= targetBytes { break }
        }
        guard let best else { throw Problem.unreadable }
        return best
    }

    static func jpeg(_ image: CGImage, quality: Double) -> Data? {
        let out = NSMutableData()
        guard let target = CGImageDestinationCreateWithData(out, UTType.jpeg.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(target, image, [kCGImageDestinationLossyCompressionQuality: quality] as CFDictionary)
        return CGImageDestinationFinalize(target) ? out as Data : nil
    }

    /// The copy that may be sent: faces are painted over, then checked again. Any doubt stops it.
    static func withoutFaces(_ data: Data) throws -> Data {
        guard let image = UIImage(data: data)?.cgImage else { throw Problem.unreadable }
        let boxes: [CGRect]
        do { boxes = try faces(in: image) } catch { throw Problem.faceCheck }
        if boxes.isEmpty { return data }
        let size = CGSize(width: image.width, height: image.height)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let covered = UIGraphicsImageRenderer(size: size, format: format).image { context in
            UIImage(cgImage: image).draw(in: CGRect(origin: .zero, size: size))
            UIColor.black.setFill()
            for b in boxes {   // Vision counts from the bottom left
                let r = CGRect(x: b.minX * size.width, y: (1 - b.maxY) * size.height, width: b.width * size.width, height: b.height * size.height)
                context.fill(r.insetBy(dx: -r.width * 0.35, dy: -r.height * 0.45))
            }
        }
        guard let result = covered.cgImage, let clean = jpeg(result, quality: 0.5),
              let left = try? faces(in: result), left.isEmpty else { throw Problem.faceCheck }
        return clean
    }

    private static func faces(in image: CGImage) throws -> [CGRect] {
        let request = VNDetectFaceRectanglesRequest()
        #if targetEnvironment(simulator)
        // The Simulator has no Neural Engine.
        if let cpu = MLComputeDevice.allComputeDevices.first(where: { if case .cpu = $0 { true } else { false } }) {
            request.setComputeDevice(cpu, for: .main)
        }
        #endif
        try VNImageRequestHandler(cgImage: image).perform([request])
        return (request.results ?? []).map(\.boundingBox)
    }
}
