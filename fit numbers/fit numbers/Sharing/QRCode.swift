//
//  QRCode.swift
//  fit numbers
//
//  QR generation (CoreImage) and clipboard helper — both cross-platform.
//

import SwiftUI
import CoreImage
import CoreImage.CIFilterBuiltins
#if os(macOS)
import AppKit
#else
import UIKit
#endif

enum QRCode {
    private static let context = CIContext()

    /// Generate a crisp QR `Image` for the given string, or nil on failure.
    static func image(from string: String) -> Image? {
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(string.utf8)
        filter.correctionLevel = "M"
        guard let output = filter.outputImage else { return nil }
        // Scale up so the code is sharp when displayed.
        let scaled = output.transformed(by: CGAffineTransform(scaleX: 10, y: 10))
        guard let cg = context.createCGImage(scaled, from: scaled.extent) else { return nil }
        #if os(macOS)
        let ns = NSImage(cgImage: cg, size: NSSize(width: scaled.extent.width,
                                                   height: scaled.extent.height))
        return Image(nsImage: ns)
        #else
        return Image(uiImage: UIImage(cgImage: cg))
        #endif
    }
}

enum Clipboard {
    static func copy(_ string: String) {
        #if os(macOS)
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(string, forType: .string)
        #else
        UIPasteboard.general.string = string
        #endif
    }

    static var contents: String? {
        #if os(macOS)
        return NSPasteboard.general.string(forType: .string)
        #else
        return UIPasteboard.general.string
        #endif
    }
}
