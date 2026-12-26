// QRCodeView.swift — renders a string as a QR code with CoreImage.
//
// Used for config export: the QR payload is the same `unbar://<code>`
// link as the copyable text (Android's format, so either app can scan
// it). Import scans it with QRScannerView or takes a pasted link.

import SwiftUI
import CoreImage
import CoreImage.CIFilterBuiltins

struct QRCodeView: View {
    var text: String
    var size: CGFloat
    var padding: CGFloat
    var cornerRadius: CGFloat

    init(text: String, size: CGFloat = 220, padding: CGFloat = 12, cornerRadius: CGFloat = 12) {
        self.text = text
        self.size = size
        self.padding = padding
        self.cornerRadius = cornerRadius
    }

    var body: some View {
        Image(uiImage: QRCodeView.makeImage(from: text) ?? UIImage())
            .interpolation(.none)
            .resizable()
            .scaledToFit()
            .frame(width: size, height: size)
            .padding(padding)
            .background(Color.white)
            .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
    }

    static func makeImage(from text: String) -> UIImage? {
        guard let data = text.data(using: .utf8) else { return nil }
        let filter = CIFilter.qrCodeGenerator()
        filter.message = data
        filter.correctionLevel = "M"
        guard let output = filter.outputImage else { return nil }
        let scale = 220.0 / output.extent.width
        let scaled = output.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
        let context = CIContext(options: nil)
        guard let cgImage = context.createCGImage(scaled, from: scaled.extent) else {
            return nil
        }
        return UIImage(cgImage: cgImage)
    }
}
