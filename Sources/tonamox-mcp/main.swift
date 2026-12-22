import Foundation
import TonamoxMCP

StdioPlumbing.ignoreSIGPIPE()

let protocolFD: Int32
do {
    protocolFD = try StdioPlumbing.isolateProtocolOutput()
} catch {
    FileHandle.standardError.write(Data("tonamox-mcp: cannot set up stdout: \(error)\n".utf8))
    exit(1)
}

let commandLine: MCPCommandLine
switch MCPCommandLine.parse(Array(CommandLine.arguments.dropFirst())) {
case .success(let parsed):
    commandLine = parsed
case .failure(.helpRequested):
    FileHandle.standardError.write(Data((MCPCommandLine.usage + "\n").utf8))
    exit(0)
case .failure(let failure):
    FileHandle.standardError.write(Data("tonamox-mcp: \(failure)\n\(MCPCommandLine.usage)\n".utf8))
    exit(2)
}

ProcessHardening.refuseDatalessMaterialization()
let files: FileSandbox
do {
    files = try FileSandbox(root: commandLine.root)
} catch {
    FileHandle.standardError.write(Data("tonamox-mcp: --root refused: \(error)\n".utf8))
    exit(2)
}

do {
    try ProcessHardening.applySeatbelt(.current(root: files.rootPath))
} catch {
    FileHandle.standardError.write(Data("tonamox-mcp: \(error); refusing to run without it\n".utf8))
    exit(1)
}

// Reports the policy the process actually runs with, so the session check can see main applied it.
let dataless = ProcessHardening.materializesDatalessFiles ? "materialized" : "refused"
FileHandle.standardError.write(Data("tonamox-mcp: dataless files \(dataless)\n".utf8))

let session = MCPStdioSession(inputFD: STDIN_FILENO, outputFD: protocolFD, tools: MCPToolCatalog.standard(files: files))
let terminationSource = session.terminate(onSignal: SIGTERM)

_ = await session.run()
terminationSource.cancel()
exit(0)
