import Foundation

/// What a manuscript import is doing, for a long one (a PDF read from its page images can
/// take a minute or more). Set `ImportProgress.$report` around `ManuscriptImporter.read`;
/// readers call `ImportProgress.post` from any thread.
public enum ImportProgress {
    public struct Step: Sendable, Equatable {
        public var message: String
        /// 0…1 when known.
        public var fraction: Double?
        public init(_ message: String, fraction: Double? = nil) {
            self.message = message
            self.fraction = fraction
        }
    }

    public typealias Report = @Sendable (Step) -> Void

    @TaskLocal public static var report: Report?

    static func post(_ message: String, done: Int? = nil, of total: Int? = nil) {
        guard let report else { return }
        report(Step(message, fraction: done.flatMap { d in total.flatMap { $0 > 0 ? Double(d) / Double($0) : nil } }))
    }
}

/// Read every page of a PDF from its image and ignore the PDF's own text ("Read Page Images"
/// when importing): for PDFs whose fonts store the wrong letters, or scans with no text at all.
public enum PDFImportMode {
    @TaskLocal public static var fromImages = false
}
