import Foundation
import Photos
import Combine

final class TakeStore: ObservableObject {
    @Published private(set) var takes: [HookScoreReport] = []

    private let fileManager = FileManager.default
    private let takesDirectoryURL: URL
    private let indexFileURL: URL

    init() {
        let docs = fileManager.urls(for: .documentDirectory, in: .userDomainMask).first!
        self.takesDirectoryURL = docs.appendingPathComponent("Takes", isDirectory: true)
        self.indexFileURL = docs.appendingPathComponent("takes_index.json")

        try? fileManager.createDirectory(at: takesDirectoryURL, withIntermediateDirectories: true)
        load()
    }

    var bestTakeID: UUID? {
        takes.max(by: { $0.totalScore < $1.totalScore })?.id
    }

    var provenWinnerHooks: [String] {
        takes
            .filter { $0.realPerformance?.isProvenWinner == true }
            .map(\.hookTranscript)
            .filter { !$0.isEmpty }
    }

    func updateRealPerformance(for reportID: UUID, log: RealPerformanceLog) {
        DispatchQueue.main.async { [weak self] in
            guard let self, let idx = self.takes.firstIndex(where: { $0.id == reportID }) else { return }
            self.takes[idx].realPerformance = log
            self.persistIndex()
        }
    }

    func makeNewVideoURL() -> (url: URL, fileName: String) {
        let fileName = "take_\(Int(Date().timeIntervalSince1970))_\(UUID().uuidString.prefix(6)).mov"
        let url = takesDirectoryURL.appendingPathComponent(fileName)
        return (url, fileName)
    }

    func save(_ report: HookScoreReport) {
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.takes.insert(report, at: 0)
            self.persistIndex()
        }
    }

    func delete(_ report: HookScoreReport) {
        if let url = report.resolvedVideoURL {
            try? fileManager.removeItem(at: url)
        }
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.takes.removeAll { $0.id == report.id }
            self.persistIndex()
        }
    }

    func exportToPhotos(report: HookScoreReport, completion: @escaping (Result<Void, Error>) -> Void) {
        guard let url = report.resolvedVideoURL, fileManager.fileExists(atPath: url.path) else {
            completion(.failure(NSError(domain: "HookDirector", code: 404, userInfo: [NSLocalizedDescriptionKey: "Video file not found."])))
            return
        }

        PHPhotoLibrary.requestAuthorization(for: .addOnly) { status in
            guard status == .authorized || status == .limited else {
                DispatchQueue.main.async {
                    completion(.failure(NSError(domain: "HookDirector", code: 403, userInfo: [NSLocalizedDescriptionKey: "Photos permission denied. Enable it in Settings."])))
                }
                return
            }

            PHPhotoLibrary.shared().performChanges({
                PHAssetChangeRequest.creationRequestForAssetFromVideo(atFileURL: url)
            }) { success, error in
                DispatchQueue.main.async {
                    if success {
                        completion(.success(()))
                    } else {
                        completion(.failure(error ?? NSError(domain: "HookDirector", code: 500, userInfo: [NSLocalizedDescriptionKey: "Failed to save video to Photos."])))
                    }
                }
            }
        }
    }

    private func load() {
        guard let data = try? Data(contentsOf: indexFileURL) else { return }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        if let decoded = try? decoder.decode([HookScoreReport].self, from: data) {
            self.takes = decoded
        }
    }

    private func persistIndex() {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = .prettyPrinted
        if let data = try? encoder.encode(takes) {
            try? data.write(to: indexFileURL, options: .atomic)
        }
    }
}
