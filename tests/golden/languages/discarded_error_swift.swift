import Foundation

func ignores(_ path: String) {
    Foundation.FileManager.default.createFile(atPath: path, contents: nil)
}

func checks(_ path: String) {
    if !Foundation.FileManager.default.createFile(atPath: path, contents: nil) {
        print("create failed")
    }
}

func propagates(_ path: String) -> Bool {
    return Foundation.FileManager.default.createFile(atPath: path, contents: nil)
}

enum Failure: Error { case missing }

func load() throws -> Int {
    throw Failure.missing
}

func handledOnlyBySwallowedError() {
    _ = try? load()
}
