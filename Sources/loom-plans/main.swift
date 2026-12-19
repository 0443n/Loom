import Foundation
import LoomCompiler
import LoomCore

let output = URL(fileURLWithPath: CommandLine.arguments[1])
try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
for path in CommandLine.arguments.dropFirst(2) {
    let input = URL(fileURLWithPath: path)
    let name = input.deletingPathExtension().lastPathComponent
    let document = try LoomCompiler.compile(String(contentsOf: input, encoding: .utf8), sourceID: name)
    try document.encoded().write(to: output.appendingPathComponent(name + ".loomb"), options: .atomic)
}
