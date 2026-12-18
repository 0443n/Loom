import Foundation
import PackagePlugin

@main
struct LoomPlans: BuildToolPlugin {
    func createBuildCommands(context: PluginContext, target: Target) throws -> [Command] {
        let folder = target.directory.appending("Plans")
        let tool = try context.tool(named: "loom-plans")
        let names = try FileManager.default.contentsOfDirectory(atPath: folder.string)
        let inputs = names.sorted().filter { $0.hasSuffix(".loom") }.map { folder.appending($0) }
        let output = context.pluginWorkDirectory.appending("Plans")
        return [.buildCommand(displayName: "Compile Loom plans", executable: tool.path,
            arguments: [output.string] + inputs.map(\.string), inputFiles: [folder, tool.path] + inputs, outputFiles: [output])]
    }
}
