import CLoomHost
import Foundation
import LoomCompiler
import LoomCore

final class Images {
    enum Art {
        case vector(LoomVector, tint: String?)
        case bitmap(UInt32, scale: Double)
    }

    private struct IconEntry: Decodable {
        let file: String
        let tint: String?
    }

    private let folder: URL?
    private let icons: [String: IconEntry]
    private let mediaFolder: URL?
    private let media: [String: String]
    private var arts: [String: Art?] = [:]
    private var handles: [String: UInt32] = [:]
    private var paths: [String: LoomVector?] = [:]
    let bitmapScale = 2.0

    init(icons folder: URL?, media: URL?) throws {
        self.folder = folder
        let index = folder?.appendingPathComponent("icons.json")
        if let index, FileManager.default.fileExists(atPath: index.path) {
            icons = try JSONDecoder().decode([String: IconEntry].self, from: Data(contentsOf: index))
        } else {
            icons = [:]
        }
        mediaFolder = media?.deletingLastPathComponent()
        self.media = try media.map { try JSONDecoder().decode([String: String].self, from: Data(contentsOf: $0)) } ?? [:]
    }

    private func open(_ url: URL) -> UInt32 {
        if let known = handles[url.path] { return known }
        let id = loom_image_open(url.path)
        handles[url.path] = id
        return id
    }

    func art(_ name: String) -> Art? {
        if let known = arts[name] { return known }
        let made = load(name)
        if made == nil { Log.missing("image", name) }
        arts[name] = .some(made)
        return made
    }

    private func load(_ name: String) -> Art? {
        if let file = lookup(name) { return .bitmap(open(file), scale: 1) }
        guard let folder else { return nil }
        let entry = icons[name] ?? IconEntry(file: name.hasPrefix("icon.") ? String(name.dropFirst(5)) + ".svg" : name + ".svg", tint: nil)
        let file = folder.appendingPathComponent(entry.file).standardizedFileURL
        guard file.path.hasPrefix(folder.standardizedFileURL.path + "/"), FileManager.default.fileExists(atPath: file.path) else { return nil }
        guard file.pathExtension == "svg" else { return .bitmap(open(file), scale: bitmapScale) }
        do {
            return .vector(try LoomSVG.compile(String(contentsOf: file, encoding: .utf8)).vector, tint: entry.tint)
        } catch {
            Log.warn("\(file.lastPathComponent): \(error)")
            return nil
        }
    }

    private func lookup(_ name: String) -> URL? {
        guard let mediaFolder, !name.isEmpty else { return nil }
        let file = media[name] ?? media.filter { $0.key.hasSuffix("*") && name.hasPrefix($0.key.dropLast()) }.max { $0.key.count < $1.key.count }?.value
        return file.map { mediaFolder.appendingPathComponent($0) }
    }

    func picture(_ name: String) -> UInt32? { lookup(name).map(open) }

    func size(_ name: String) -> CGSize? {
        switch art(name) {
        case let .vector(vector, _)?: return vector.size
        case let .bitmap(id, scale)?:
            guard loom_image_state(id) == 1 else { return nil }
            return CGSize(width: Double(loom_image_width(id)) / scale, height: Double(loom_image_height(id)) / scale)
        case nil: return nil
        }
    }

    func path(_ data: String) -> LoomVector? {
        if let known = paths[data] { return known }
        let clean = data.filter { $0 != "\"" && $0 != "<" && $0 != "&" }
        let made = try? LoomSVG.compile("<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"100\" height=\"100\" viewBox=\"0 0 100 100\"><path d=\"\(clean)\"/></svg>").vector
        if paths.count > 512 { paths.removeAll() }
        paths[data] = .some(made)
        return made
    }
}
