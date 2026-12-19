import Foundation
import UtatanePlatformMacOS
import UtataneShell

let arguments = CommandLine.arguments
guard arguments.count == 4 else {
    FileHandle.standardError.write(Data("utatane-dump-surface SHELL_DIRECTORY SURFACE_IDS NEW_OUTPUT_DIRECTORY\n".utf8))
    exit(2)
}

do {
    let directory = URL(filePath: arguments[3], directoryHint: .isDirectory)
    let shell = try ShellLoader().load(from: URL(filePath: arguments[1], directoryHint: .isDirectory))
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
    let count = try SurfaceWindowController.dumpOffline(shell: shell, surfaces: arguments[2], to: directory)
    print(count)
    if count == 0 {
        exit(1)
    }
} catch {
    FileHandle.standardError.write(Data((error.localizedDescription + "\n").utf8))
    exit(1)
}
