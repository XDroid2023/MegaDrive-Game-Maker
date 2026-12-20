import Foundation
import CryptoKit

struct Problem: LocalizedError {
    let errorDescription: String?
    init(_ text: String) { errorDescription = text }
}

struct Cartridge {
    let url: URL
    let bytes: Data
    static let types = ["md", "gen", "bin", "smd"]

    init(_ file: URL) throws {
        guard Self.types.contains(file.pathExtension.lowercased()),
              let size = try file.resourceValues(forKeys: [.fileSizeKey]).fileSize,
              (512...33554944).contains(size) else {
            throw Problem("Choose an uncompressed Mega Drive cartridge (.md, .gen, .bin or .smd), up to 32 MB.")
        }
        url = file
        var data = try Data(contentsOf: file)
        guard data.count == size else { throw Problem("The file changed. Select it again.") }
        let sega = Data("SEGA".utf8)
        if !data[256..<260].elementsEqual(sega), size % 16384 == 512, size > 512 {
            if data[768..<772].elementsEqual(sega) {
                data = Data(data.dropFirst(512))
            } else {
                // SMD dumps store odd bytes first in each 16 KiB block.
                var raw = Data(count: size - 512)
                for base in stride(from: 0, to: raw.count, by: 16384) {
                    for i in 0..<8192 {
                        raw[base+2*i] = data[512+base+8192+i]
                        raw[base+2*i+1] = data[512+base+i]
                    }
                }
                data = raw
            }
        }
        let header = String(decoding: data[256..<272], as: UTF8.self)
        guard header.hasPrefix("SEGA"), !header.contains("32X"), data.count <= 33554432 else {
            throw Problem("No supported Mega Drive header found. Use a standard cartridge dump, not a CD, 32X or archive.")
        }
        bytes = data
    }

    func build(title: String, destination: URL, artwork: Artwork?, hdAudio: Bool) throws {
        let name = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, !name.hasPrefix("."), name.utf8.count <= 150,
              name.rangeOfCharacter(from: CharacterSet(charactersIn: "/:").union(.controlCharacters)) == nil else {
            throw Problem("Enter a shorter game name without /, : or a leading dot.")
        }
        guard destination.pathExtension.lowercased() == "pkg" else { throw Problem("Choose a .pkg destination.") }
        let fm = FileManager.default
        let temp = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let root = temp.appendingPathComponent("root")
        try fm.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: temp) }
        let id = "local.megapack.g" + SHA256.hash(data: bytes).prefix(12).map { String(format: "%02x", $0) }.joined()
        let filename = "\(name) (MegaPack).app"
        let app = root.appendingPathComponent(filename)
        let contents = app.appendingPathComponent("Contents")
        try fm.createDirectory(at: app, withIntermediateDirectories: false)
        try fm.copyItem(at: Bundle.main.resourceURL!.appendingPathComponent("PlayerTemplate"), to: contents)
        try bytes.write(to: contents.appendingPathComponent("Resources/cartridge.md"))
        func plist(_ value: Any, _ file: URL) throws {
            try PropertyListSerialization.data(fromPropertyList: value, format: .xml, options: 0).write(to: file)
        }
        try plist(["CFBundleName": name, "CFBundleDisplayName": name, "CFBundleExecutable": "Player",
                   "CFBundleIconFile": "Icon", "CFBundleIdentifier": id, "CFBundlePackageType": "APPL",
                   "MegaPackHDAudio": hdAudio,
                   "CFBundleVersion": "4", "CFBundleShortVersionString": "1.3", "LSMinimumSystemVersion": "13.0"],
                  contents.appendingPathComponent("Info.plist"))
        let components = temp.appendingPathComponent("components.plist")
        try plist([["RootRelativeBundlePath": filename, "BundleIsRelocatable": false,
                    "BundleIsVersionChecked": true, "BundleHasStrictIdentifier": true,
                    "BundleOverwriteAction": "upgrade"]], components)
        func run(_ path: String, _ args: [String]) throws {
            let task = Process(), pipe = Pipe()
            task.executableURL = URL(fileURLWithPath: path)
            task.arguments = args
            task.standardError = pipe
            try task.run()
            let log = pipe.fileHandleForReading.readDataToEndOfFile()
            task.waitUntilExit()
            if task.terminationStatus != 0 { throw Problem("\(path) failed: \(String(decoding: log, as: UTF8.self))") }
        }
        if let artwork {
            try artwork.png.write(to: contents.appendingPathComponent("Resources/Cover.png"))
            let icons = temp.appendingPathComponent("Cover.iconset")
            try artwork.writeIcons(to: icons)
            try run("/usr/bin/iconutil", ["-c", "icns", icons.path, "-o",
                                         contents.appendingPathComponent("Resources/Icon.icns").path])
        }
        try run("/usr/bin/codesign", ["--force", "--sign", "-", app.path])
        let output = temp.appendingPathComponent("output.pkg")
        try run("/usr/bin/pkgbuild", ["--root", root.path, "--component-plist", components.path,
            "--identifier", id, "--version", "4", "--install-location", "/Applications", output.path])
        try Data(contentsOf: output).write(to: destination, options: .atomic)
    }
}
