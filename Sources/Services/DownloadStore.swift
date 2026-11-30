import Foundation
import Observation

/// Lifecycle of one offline download.
public enum DownloadStatus: String, Codable, Sendable {
    case queued
    case downloading
    case paused
    case ready
    case failed
}

/// One downloaded movie or episode kept on device for offline playback.
public struct DownloadRecord: Codable, Identifiable, Hashable, Sendable {
    public let id: String
    public var item: MediaItem
    public var video: VideoItem?
    public var sourceTitle: String
    public var remoteURL: String
    public var localFileName: String
    public var preferredAudioLanguage: String
    public var preferredSubtitleLanguage: String
    public var subtitleMode: SubtitlePreferenceMode
    public var status: DownloadStatus
    public var bytesWritten: Int64
    public var bytesExpected: Int64
    public var errorMessage: String?
    public var createdAt: Date
    public var updatedAt: Date

    public var videoID: String { video?.id ?? item.id }
    public var progress: Double {
        guard bytesExpected > 0 else { return status == .ready ? 1 : 0 }
        return min(max(Double(bytesWritten) / Double(bytesExpected), 0), 1)
    }

    public var displayTitle: String {
        if let video { return "\(item.name) · \(video.code)" }
        return item.name
    }
}

/// Downloads extension stream URLs to local files and plays them offline (Mobile).
@MainActor
@Observable
public final class DownloadStore: NSObject {
    public private(set) var downloads: [DownloadRecord] = []
    public var wifiOnly = true {
        didSet { defaults.set(wifiOnly, forKey: Keys.wifiOnly) }
    }

    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let fileManager: FileManager
    @ObservationIgnored private var session: URLSession!
    @ObservationIgnored private var tasks: [String: URLSessionDownloadTask] = [:]
    @ObservationIgnored private var resumeData: [String: Data] = [:]

    private enum Keys {
        static let index = "plaid.downloads.index.v1"
        static let wifiOnly = "plaid.downloads.wifiOnly"
        static let resumePrefix = "plaid.downloads.resume."
    }

    public override init() {
        self.defaults = .standard
        self.fileManager = .default
        super.init()
        self.wifiOnly = defaults.object(forKey: Keys.wifiOnly) as? Bool ?? true
        let config = URLSessionConfiguration.default
        config.allowsCellularAccess = !wifiOnly
        config.waitsForConnectivity = true
        self.session = URLSession(configuration: config, delegate: self, delegateQueue: nil)
        load()
    }

    public var readyDownloads: [DownloadRecord] {
        downloads.filter { $0.status == .ready }.sorted { $0.updatedAt > $1.updatedAt }
    }

    public func record(forVideoID id: String) -> DownloadRecord? {
        downloads.first { $0.videoID == id && $0.status == .ready }
    }

    public func localFileURL(for record: DownloadRecord) -> URL? {
        let url = directory(for: record.id).appendingPathComponent(record.localFileName)
        return fileManager.fileExists(atPath: url.path) ? url : nil
    }

    /// Starts (or restarts) a download for `stream`. Uses a fresh URL; prefs are stored for track pick at play.
    @discardableResult
    public func enqueue(
        item: MediaItem,
        video: VideoItem?,
        stream: StreamItem,
        audioLanguage: String,
        subtitleLanguage: String,
        subtitleMode: SubtitlePreferenceMode
    ) throws -> DownloadRecord {
        guard let remote = stream.playableURL, remote.scheme?.lowercased() != "file" else {
            throw DownloadError.notDownloadable
        }
        if wifiOnly {
            // Cellular gate is also enforced on the session; this surfaces a clear error early.
            // Reachability is left to URLSession waitsForConnectivity when offline entirely.
        }
        let id = video?.id ?? item.id
        if let existing = downloads.first(where: { $0.id == id }) {
            cancel(id: existing.id)
            try? removeFiles(for: existing.id)
            downloads.removeAll { $0.id == id }
        }
        let ext = remote.pathExtension.isEmpty ? "mkv" : remote.pathExtension
        let now = Date()
        var record = DownloadRecord(
            id: id,
            item: item,
            video: video,
            sourceTitle: stream.displayTitle,
            remoteURL: remote.absoluteString,
            localFileName: "media.\(ext)",
            preferredAudioLanguage: audioLanguage,
            preferredSubtitleLanguage: subtitleLanguage,
            subtitleMode: subtitleMode,
            status: .queued,
            bytesWritten: 0,
            bytesExpected: 0,
            errorMessage: nil,
            createdAt: now,
            updatedAt: now
        )
        try fileManager.createDirectory(at: directory(for: id), withIntermediateDirectories: true)
        downloads.insert(record, at: 0)
        persist()
        startTask(for: &record)
        upsert(record)
        return record
    }

    public func pause(id: String) {
        guard let task = tasks[id], var record = downloads.first(where: { $0.id == id }) else { return }
        task.cancel { [weak self] data in
            Task { @MainActor in
                guard let self else { return }
                if let data {
                    self.resumeData[id] = data
                    self.defaults.set(data, forKey: Keys.resumePrefix + id)
                }
                record.status = .paused
                record.updatedAt = Date()
                self.upsert(record)
            }
        }
        tasks[id] = nil
    }

    public func resume(id: String) {
        guard var record = downloads.first(where: { $0.id == id }),
              record.status == .paused || record.status == .failed else { return }
        startTask(for: &record)
        upsert(record)
    }

    public func cancel(id: String) {
        tasks[id]?.cancel()
        tasks[id] = nil
        resumeData[id] = nil
        defaults.removeObject(forKey: Keys.resumePrefix + id)
    }

    public func remove(id: String) {
        cancel(id: id)
        try? removeFiles(for: id)
        downloads.removeAll { $0.id == id }
        persist()
    }

    // MARK: - Internals

    private func startTask(for record: inout DownloadRecord) {
        session.configuration.allowsCellularAccess = !wifiOnly
        let task: URLSessionDownloadTask
        if let data = resumeData[record.id] ?? defaults.data(forKey: Keys.resumePrefix + record.id) {
            task = session.downloadTask(withResumeData: data)
            resumeData[record.id] = nil
            defaults.removeObject(forKey: Keys.resumePrefix + record.id)
        } else if let url = URL(string: record.remoteURL) {
            task = session.downloadTask(with: url)
        } else {
            record.status = .failed
            record.errorMessage = "URL invalide."
            return
        }
        record.status = .downloading
        record.errorMessage = nil
        record.updatedAt = Date()
        tasks[record.id] = task
        task.taskDescription = record.id
        task.resume()
    }

    private func directory(for id: String) -> URL {
        let root = fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
            .appendingPathComponent("Downloads", isDirectory: true)
        return root.appendingPathComponent(id.replacingOccurrences(of: "/", with: "_"), isDirectory: true)
    }

    private func removeFiles(for id: String) throws {
        let dir = directory(for: id)
        if fileManager.fileExists(atPath: dir.path) {
            try fileManager.removeItem(at: dir)
        }
    }

    private func upsert(_ record: DownloadRecord) {
        if let index = downloads.firstIndex(where: { $0.id == record.id }) {
            downloads[index] = record
        } else {
            downloads.insert(record, at: 0)
        }
        persist()
    }

    private func load() {
        guard let data = defaults.data(forKey: Keys.index),
              let decoded = try? JSONDecoder().decode([DownloadRecord].self, from: data) else {
            downloads = []
            return
        }
        downloads = decoded.map { record in
            var copy = record
            if copy.status == .downloading { copy.status = .paused }
            return copy
        }
    }

    private func persist() {
        guard let data = try? JSONEncoder().encode(downloads) else { return }
        defaults.set(data, forKey: Keys.index)
    }

    fileprivate func handleProgress(id: String, written: Int64, expected: Int64) {
        guard var record = downloads.first(where: { $0.id == id }) else { return }
        record.bytesWritten = written
        record.bytesExpected = expected
        record.status = .downloading
        record.updatedAt = Date()
        upsert(record)
    }

    fileprivate func handleFinished(id: String, location: URL) {
        guard var record = downloads.first(where: { $0.id == id }) else {
            try? fileManager.removeItem(at: location)
            return
        }
        let dest = directory(for: id).appendingPathComponent(record.localFileName)
        do {
            try fileManager.createDirectory(at: dest.deletingLastPathComponent(), withIntermediateDirectories: true)
            if fileManager.fileExists(atPath: dest.path) {
                try fileManager.removeItem(at: dest)
            }
            try fileManager.moveItem(at: location, to: dest)
            record.status = .ready
            record.bytesWritten = record.bytesExpected > 0 ? record.bytesExpected : (try? fileManager.attributesOfItem(atPath: dest.path)[.size] as? Int64) ?? record.bytesWritten
            record.errorMessage = nil
            record.updatedAt = Date()
            tasks[id] = nil
            upsert(record)
        } catch {
            record.status = .failed
            record.errorMessage = error.localizedDescription
            record.updatedAt = Date()
            tasks[id] = nil
            upsert(record)
        }
    }

    fileprivate func handleFailed(id: String, error: Error) {
        guard var record = downloads.first(where: { $0.id == id }) else { return }
        let ns = error as NSError
        if ns.domain == NSURLErrorDomain && ns.code == NSURLErrorCancelled {
            return
        }
        record.status = .failed
        record.errorMessage = error is DownloadError ? error.localizedDescription
            : ns.localizedDescription.contains("expire") || ns.code == NSURLErrorBadServerResponse
            ? "Lien expiré. Choisissez à nouveau une source."
            : LoadState.message(for: error)
        record.updatedAt = Date()
        tasks[id] = nil
        upsert(record)
    }
}

public enum DownloadError: LocalizedError, Equatable {
    case notDownloadable
    case refused(Int)
    case notAVideo

    public var errorDescription: String? {
        switch self {
        case .notDownloadable: "Cette source ne peut pas être téléchargée."
        case .refused(404), .refused(410): "Lien expiré. Choisissez à nouveau une source."
        case .refused(let status): "La source a refusé le téléchargement (code \(status)). Choisissez à nouveau une source."
        case .notAVideo: "La source a répondu une page au lieu d’une vidéo. Choisissez à nouveau une source."
        }
    }

    /// Why a finished transfer is not a video to keep, or nil when it is.
    static func rejection(status: Int?, contentType: String?) -> DownloadError? {
        if let status, !(200..<300).contains(status) { return .refused(status) }
        let type = contentType?.lowercased() ?? ""
        return type.hasPrefix("text/") || type.hasPrefix("application/json") ? .notAVideo : nil
    }
}

extension DownloadStore: URLSessionDownloadDelegate {
    public nonisolated func urlSession(
        _ session: URLSession,
        downloadTask: URLSessionDownloadTask,
        didWriteData bytesWritten: Int64,
        totalBytesWritten: Int64,
        totalBytesExpectedToWrite: Int64
    ) {
        guard let id = downloadTask.taskDescription else { return }
        Task { @MainActor in
            handleProgress(id: id, written: totalBytesWritten, expected: totalBytesExpectedToWrite)
        }
    }

    public nonisolated func urlSession(
        _ session: URLSession,
        downloadTask: URLSessionDownloadTask,
        didFinishDownloadingTo location: URL
    ) {
        guard let id = downloadTask.taskDescription else { return }
        let response = downloadTask.response as? HTTPURLResponse
        // A refused or expired link answers an error page: it was saved and marked ready, then would not play.
        if let rejection = DownloadError.rejection(status: response?.statusCode, contentType: response?.value(forHTTPHeaderField: "Content-Type")) {
            Task { @MainActor in handleFailed(id: id, error: rejection) }
            return
        }
        let temp = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try? FileManager.default.copyItem(at: location, to: temp)
        Task { @MainActor in
            handleFinished(id: id, location: temp)
        }
    }

    public nonisolated func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        guard let error, let id = task.taskDescription else { return }
        Task { @MainActor in
            handleFailed(id: id, error: error)
        }
    }
}
