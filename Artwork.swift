import AppKit
import CryptoKit
import ImageIO

extension Cartridge {
    var productID: String {
        let text = String(decoding: bytes[0x180..<0x18e].filter { (33...126).contains($0) }, as: UTF8.self).uppercased()
        return text.hasPrefix("GM") ? String(text.dropFirst(2)) : text
    }
}

struct Artwork {
    let png: Data
    let image: CGImage
    private static let catalog: [String: String] = {
        guard let url = Bundle.main.url(forResource: "Artwork", withExtension: "json"),
              let data = try? Data(contentsOf: url) else { return [:] }
        return (try? JSONDecoder().decode([String: String].self, from: data)) ?? [:]
    }()

    init(_ data: Data) throws {
        guard data.count <= 16_777_216,
              let source = CGImageSourceCreateWithData(data as CFData, nil),
              let decoded = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: 2048
              ] as CFDictionary),
              let bytes = NSBitmapImageRep(cgImage: decoded).representation(using: .png, properties: [:])
        else { throw Problem("Choose a valid image under 16 MB.") }
        image = decoded
        png = bytes
    }

    static func fetch(_ rom: Cartridge) async throws -> Artwork? {
        // Shared serials are common. Prefer the exact dump when available.
        let hash = Insecure.SHA1.hash(data: rom.bytes).map { String(format: "%02x", $0) }.joined()
        let serial = rom.productID.filter { $0.isLetter || $0.isNumber }
        guard let name = catalog[hash] ?? catalog[serial] else { return nil }
        let url = URL(string: "https://raw.githubusercontent.com/libretro-thumbnails/Sega_-_Mega_Drive_-_Genesis/master/Named_Boxarts/")!
            .appendingPathComponent(name + ".png")
        let cache = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("local.megapack.converter/Covers")
        let file = cache.appendingPathComponent(name + ".png")
        if let data = try? Data(contentsOf: file), let art = try? Artwork(data) { return art }
        let (data, response) = try await URLSession.shared.data(for: URLRequest(url: url, timeoutInterval: 10))
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
        let art = try Artwork(data)
        try? FileManager.default.createDirectory(at: cache, withIntermediateDirectories: true)
        try? art.png.write(to: file, options: .atomic)
        return art
    }

    func writeIcons(to directory: URL) throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
        for size in [16,32,128,256,512] {
            for scale in [1,2] {
                let n = size * scale
                guard let ctx = CGContext(data: nil, width: n, height: n, bitsPerComponent: 8, bytesPerRow: 0,
                                          space: CGColorSpaceCreateDeviceRGB(),
                                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
                else { throw Problem("Could not create the game icon.") }
                let factor = CGFloat(n) / CGFloat(max(image.width, image.height))
                let w = CGFloat(image.width) * factor, h = CGFloat(image.height) * factor
                ctx.interpolationQuality = .high
                ctx.draw(image, in: CGRect(x: (CGFloat(n)-w)/2, y: (CGFloat(n)-h)/2, width: w, height: h))
                guard let icon = ctx.makeImage(),
                      let data = NSBitmapImageRep(cgImage: icon).representation(using: .png, properties: [:])
                else { throw Problem("Could not render the game icon.") }
                let filename = "icon_\(size)x\(size)\(scale == 2 ? "@2x" : "").png"
                try data.write(to: directory.appendingPathComponent(filename))
            }
        }
    }

    func markInstaller(_ url: URL) {
        let icon = NSImage(cgImage: image, size: .zero)
        NSWorkspace.shared.setIcon(icon, forFile: url.path, options: [])
    }
}
