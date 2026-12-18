import CleanCore
import Foundation

// Builds the sample home folder used by demo mode and the tests, at the path given.
// The path must not exist yet, so nothing that is already on disk can be overwritten.
let arguments = CommandLine.arguments.dropFirst()
guard let path = arguments.first else {
    FileHandle.standardError.write(Data("usage: make-fixture <new-folder> [--small]\n".utf8))
    exit(64)
}
let base = URL(fileURLWithPath: path).standardizedFileURL
guard !FileManager.default.fileExists(atPath: base.path) else {
    FileHandle.standardError.write(Data("\(base.path) already exists. Give a folder that does not exist yet.\n".utf8))
    exit(73)
}
do {
    let root = try DemoFixture.create(at: base, scale: arguments.contains("--small") ? .reduced(1024) : .automatic)
    print(root.home.path)
} catch {
    FileHandle.standardError.write(Data("Could not create the sample files: \(error.localizedDescription)\n".utf8))
    exit(1)
}
