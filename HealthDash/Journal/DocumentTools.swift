import PDFKit
import UIKit

/// Turns whatever you pick into one PDF, so every document is kept, opened and backed up the same way.
enum DocumentTools {
    enum Problem: LocalizedError {
        case unreadable, tooBig
        var errorDescription: String? {
            switch self {
            case .unreadable: "That file couldn't be read. Pick a PDF or a photo."
            case .tooBig: "That file is over 40 MB. Pick a smaller one, or scan the pages instead."
            }
        }
    }

    static let maxBytes = 40_000_000

    /// A PDF is kept exactly as it is. A photo becomes a one-page PDF.
    static func pdf(from data: Data) throws -> Data {
        if data.starts(with: Data("%PDF".utf8)) {
            guard data.count <= maxBytes else { throw Problem.tooBig }
            guard PDFDocument(data: data) != nil else { throw Problem.unreadable }
            return data
        }
        return try pdf(pages: [data])
    }

    /// Pages are shrunk, but stay sharp enough to read small print.
    static func pdf(pages: [Data]) throws -> Data {
        guard !pages.isEmpty else { throw Problem.unreadable }
        let images = try pages.map { page -> UIImage in
            guard let small = try? PhotoTools.shrink(page, maxSide: 2200, targetBytes: 900_000, qualities: [0.6, 0.45]),
                  let image = UIImage(data: small) else { throw Problem.unreadable }
            return image
        }
        let result = UIGraphicsPDFRenderer(bounds: CGRect(x: 0, y: 0, width: 595, height: 842)).pdfData { context in
            for image in images {
                let page = CGRect(x: 0, y: 0, width: 595, height: 595 * image.size.height / image.size.width)
                context.beginPage(withBounds: page, pageInfo: [:])
                image.draw(in: page)
            }
        }
        guard result.count <= maxBytes else { throw Problem.tooBig }
        return result
    }
}
