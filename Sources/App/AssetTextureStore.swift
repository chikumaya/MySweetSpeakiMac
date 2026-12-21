import AppKit
import ImageIO
import SpriteKit

/// Central cache for `SKTexture`, multi-frame GIF animations, and `NSImage` assets.
///
/// Indexing the asset directory once on initialization avoids repeated filesystem
/// lookups and texture uploads during 60fps SpriteKit frames or SwiftUI redraws.
@MainActor
final class AssetTextureStore {
    let assetsRootURL: URL

    private var relativePathIndex: [String: URL] = [:]
    private var basenameIndex: [String: URL] = [:]
    private var staticTextureCache: [String: SKTexture] = [:]
    private var gifFramesCache: [String: AnimatedTextureSequence] = [:]
    private var nsImageCache: [String: NSImage] = [:]

    struct AnimatedTextureSequence {
        let textures: [SKTexture]
        let frameDuration: TimeInterval
    }

    init(assetsRootURL: URL? = nil) {
        self.assetsRootURL = assetsRootURL ?? Self.discoverAssetsRootURL()
        buildAssetIndex()
    }

    static func discoverAssetsRootURL() -> URL {
        let fm = FileManager.default
        if let bundleAssets = Bundle.main.resourceURL?.appendingPathComponent("assets", isDirectory: true),
           fm.fileExists(atPath: bundleAssets.path) {
            return bundleAssets
        }
        let cwdAssets = URL(fileURLWithPath: fm.currentDirectoryPath, isDirectory: true)
            .appendingPathComponent("Resources/assets", isDirectory: true)
        if fm.fileExists(atPath: cwdAssets.path) {
            return cwdAssets
        }
        let sourceRelative = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent() // App
            .deletingLastPathComponent() // Sources
            .deletingLastPathComponent() // Project root
            .appendingPathComponent("Resources/assets", isDirectory: true)
        return sourceRelative
    }

    private func buildAssetIndex() {
        let fm = FileManager.default
        guard let enumerator = fm.enumerator(
            at: assetsRootURL,
            includingPropertiesForKeys: [.isRegularFileKey],
            options: [.skipsHiddenFiles]
        ) else {
            return
        }
        let rootPath = assetsRootURL.standardizedFileURL.path
        for case let fileURL as URL in enumerator {
            guard (try? fileURL.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true else {
                continue
            }
            let stdURL = fileURL.standardizedFileURL
            let fullPath = stdURL.path
            let relPath: String
            if fullPath.hasPrefix(rootPath + "/") {
                relPath = String(fullPath.dropFirst(rootPath.count + 1))
            } else {
                relPath = stdURL.lastPathComponent
            }
            relativePathIndex[relPath] = stdURL
            relativePathIndex[relPath.lowercased()] = stdURL

            let base = stdURL.lastPathComponent
            if basenameIndex[base] == nil {
                basenameIndex[base] = stdURL
            }
            let baseLower = base.lowercased()
            if basenameIndex[baseLower] == nil {
                basenameIndex[baseLower] = stdURL
            }
        }
    }

    func resolveURL(for assetPath: String?) -> URL? {
        guard let raw = assetPath?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty else {
            return nil
        }
        var normalized = raw.replacingOccurrences(of: "\\", with: "/")
        while normalized.hasPrefix("./") {
            normalized.removeFirst(2)
        }
        if normalized.hasPrefix("assets/") {
            normalized.removeFirst("assets/".count)
        }
        if let exact = relativePathIndex[normalized] ?? relativePathIndex[normalized.lowercased()] {
            return exact
        }
        let lastComponent = (normalized as NSString).lastPathComponent
        if let byBase = basenameIndex[lastComponent] ?? basenameIndex[lastComponent.lowercased()] {
            return byBase
        }
        let direct = assetsRootURL.appendingPathComponent(normalized)
        if FileManager.default.fileExists(atPath: direct.path) {
            relativePathIndex[normalized] = direct
            return direct
        }
        return nil
    }

    func nsImage(for assetPath: String?) -> NSImage? {
        guard let url = resolveURL(for: assetPath) else { return nil }
        let key = url.path
        if let cached = nsImageCache[key] {
            return cached
        }
        guard let image = NSImage(contentsOf: url) else { return nil }
        nsImageCache[key] = image
        return image
    }

    func texture(for assetPath: String?) -> SKTexture? {
        if let gif = animatedTextures(for: assetPath), let first = gif.textures.first {
            return first
        }
        guard let url = resolveURL(for: assetPath) else { return nil }
        let key = url.path
        if let cached = staticTextureCache[key] {
            return cached
        }
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let cgImage = CGImageSourceCreateImageAtIndex(source, 0, nil) else {
            guard let nsImg = nsImage(for: assetPath) else { return nil }
            let tex = SKTexture(image: nsImg)
            tex.filteringMode = .linear
            staticTextureCache[key] = tex
            return tex
        }
        let tex = SKTexture(cgImage: cgImage)
        tex.filteringMode = .linear
        staticTextureCache[key] = tex
        return tex
    }

    func animatedTextures(for assetPath: String?) -> AnimatedTextureSequence? {
        guard let url = resolveURL(for: assetPath),
              url.pathExtension.lowercased() == "gif" else {
            return nil
        }
        let key = url.path
        if let cached = gifFramesCache[key] {
            return cached
        }
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else {
            return nil
        }
        let count = CGImageSourceGetCount(source)
        guard count > 1 else {
            return nil
        }

        var frames: [SKTexture] = []
        frames.reserveCapacity(count)
        var totalDelay: TimeInterval = 0

        for idx in 0..<count {
            guard let cgImage = CGImageSourceCreateImageAtIndex(source, idx, nil) else { continue }
            let tex = SKTexture(cgImage: cgImage)
            tex.filteringMode = .linear
            frames.append(tex)

            var delay: TimeInterval = 0.08
            if let props = CGImageSourceCopyPropertiesAtIndex(source, idx, nil) as? [CFString: Any],
               let gifDict = props[kCGImagePropertyGIFDictionary] as? [CFString: Any] {
                if let unclamped = gifDict[kCGImagePropertyGIFUnclampedDelayTime] as? Double, unclamped > 0 {
                    delay = unclamped
                } else if let standard = gifDict[kCGImagePropertyGIFDelayTime] as? Double, standard > 0 {
                    delay = standard
                }
            }
            totalDelay += max(0.04, delay)
        }

        guard !frames.isEmpty else { return nil }
        let avgDuration = max(0.04, totalDelay / Double(frames.count))
        let sequence = AnimatedTextureSequence(textures: frames, frameDuration: avgDuration)
        gifFramesCache[key] = sequence
        return sequence
    }
}
