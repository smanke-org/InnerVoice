import Foundation
import Testing
@testable import InnerVoiceKit

/// `Zip.unpackInProcess` is how the Mac App Store build (sandboxed) opens .docx, .odt,
/// .epub and .pages files; it must read what ditto writes, and match ditto's result.
struct ZipUnpackTests {
    private func folder() -> URL {
        let url = FileManager.default.temporaryDirectory.appending(path: "InnerVoiceZipTests-\(UUID().uuidString)")
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    @Test func readsWhatDittoWrites() throws {
        let dir = folder()
        defer { try? FileManager.default.removeItem(at: dir) }
        let root = dir.appending(path: "book")
        let files = [
            "mimetype": "application/epub+zip",
            "META-INF/container.xml": "<container/>",
            "OEBPS/Text/chapter one.xhtml": String(repeating: "The road ran on past the mill. ", count: 200),
        ]
        for (name, text) in files {
            let url = root.appending(path: name)
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try text.write(to: url, atomically: true, encoding: .utf8)
        }
        let zip = dir.appending(path: "book.epub")
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
        p.arguments = ["-c", "-k", "--sequesterRsrc", root.path, zip.path]
        try p.run()
        p.waitUntilExit()

        let out = dir.appending(path: "out")
        try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
        try Zip.unpackInProcess(zip, into: out)
        for (name, text) in files {
            #expect(try String(contentsOf: out.appending(path: name), encoding: .utf8) == text)
        }
    }

    @Test func refusesNamesOutsideTheFolder() throws {
        let dir = folder()
        defer { try? FileManager.default.removeItem(at: dir) }
        let zip = dir.appending(path: "bad.zip")
        try ZipFile.make([("../escaped.txt", Data("no".utf8))]).write(to: zip)
        let out = dir.appending(path: "out")
        try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
        #expect(throws: ImportError.self) { try Zip.unpackInProcess(zip, into: out) }
        #expect(!FileManager.default.fileExists(atPath: dir.appending(path: "escaped.txt").path))
    }
}
