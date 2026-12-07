import Foundation
func generate() {
_ = FileManager.default.createFile(atPath: "assets/swift.svg", contents: Data("<svg/>".utf8))
_ = FileManager.default.createFile(atPath: "assets/linked-swift.svg", contents: Data("<svg/>".utf8))
}
