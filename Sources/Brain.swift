import Foundation
import UIKit

/// Pobiera Bielika na telefon i zadaje mu pytania. Po pobraniu internet nie jest potrzebny.
final class Brain: NSObject, ObservableObject, URLSessionDownloadDelegate {
    enum State: Equatable { case none, downloading(Double), ready, failed(String) }
    @Published var state: State = .none
    var note: (String) -> Void = { _ in }

    static let source = URL(string: "https://huggingface.co/speakleash/Bielik-1.5B-v3.0-Instruct-GGUF/resolve/main/Bielik-1.5B-v3.0-Instruct.Q8_0.gguf")!
    private static let file: URL = {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("bielik.gguf")
    }()
    private let queue = DispatchQueue(label: "pager.bielik", qos: .userInitiated)
    private var llama: Llama?            // tylko na queue
    private lazy var session: URLSession = {
        let c = URLSessionConfiguration.background(withIdentifier: "pl.nb.pager.bielik")
        c.allowsCellularAccess = false
        c.sessionSendsLaunchEvents = false
        return URLSession(configuration: c, delegate: self, delegateQueue: .main)
    }()

    override init() {
        super.init()
        if Self.valid(Self.file) { state = .ready }
        session.getAllTasks { tasks in
            DispatchQueue.main.async { if !tasks.isEmpty, self.state == .none { self.state = .downloading(0) } }
        }
        NotificationCenter.default.addObserver(forName: UIApplication.didReceiveMemoryWarningNotification, object: nil, queue: .main) { [weak self] _ in
            guard let self else { return }
            self.queue.async { self.llama = nil }
            self.note("mało pamięci, Bielik zwolniony do następnego pytania")
        }
    }

    var isReady: Bool { state == .ready }

    func download() {
        guard state != .ready else { return }
        if case .downloading = state { return }
        state = .downloading(0)
        session.downloadTask(with: Self.source).resume()
        note("BIELIK: pobieranie")
    }

    func cancel() {
        session.getAllTasks { $0.forEach { $0.cancel() } }
        state = .none
    }

    func delete() {
        queue.async { self.llama = nil; try? FileManager.default.removeItem(at: Self.file) }
        state = .none
        note("BIELIK: usunięty")
    }

    /// Wczytuje model od razu przy starcie słuchania, żeby pierwsze pytanie nie czekało.
    func warm() {
        guard isReady else { return }
        queue.async { if self.llama == nil { self.llama = Llama(path: Self.file.path); _ = self.llama?.answer("Cześć", limit: 1) } }
    }

    /// Odpowiedź wraca na główny wątek; nil, gdy się nie udało.
    func answer(_ prompt: String, _ done: @escaping (String?) -> Void) {
        queue.async {
            let t = Date()
            var loaded = 0.0
            if self.llama == nil { self.llama = Llama(path: Self.file.path); loaded = Date().timeIntervalSince(t) }
            let said = self.llama?.answer(prompt), took = Date().timeIntervalSince(t), ok = self.llama != nil
            DispatchQueue.main.async {
                self.note(ok ? String(format: "BIELIK: %.1f s, w tym wczytanie %.1f s, pamięć %d MB", took, loaded, Voice.memory()) : "BŁĄD: Bielik się nie wczytał")
                done(said)
            }
        }
    }

    /// Pełny plik modelu, a nie strona z błędem.
    private static func valid(_ url: URL) -> Bool {
        guard let h = try? FileHandle(forReadingFrom: url) else { return false }
        defer { try? h.close() }
        let head = (try? h.read(upToCount: 4)) ?? Data(), size = (try? h.seekToEnd()) ?? 0
        return head == Data("GGUF".utf8) && size > 1_500_000_000
    }

    // MARK: Pobieranie

    func urlSession(_ s: URLSession, downloadTask: URLSessionDownloadTask, didWriteData: Int64, totalBytesWritten done: Int64, totalBytesExpectedToWrite all: Int64) {
        state = .downloading(all > 0 ? Double(done) / Double(all) : 0)
    }

    func urlSession(_ s: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo at: URL) {
        let code = (downloadTask.response as? HTTPURLResponse)?.statusCode ?? 0
        guard code == 200 || code == 206, Self.valid(at) else {
            state = .failed("serwer oddał zły plik (\(code))")
            note("BŁĄD: Bielik, zły plik, kod \(code)")
            return
        }
        do {
            try? FileManager.default.removeItem(at: Self.file)
            try FileManager.default.moveItem(at: at, to: Self.file)
            try FileManager.default.setAttributes([.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication], ofItemAtPath: Self.file.path)
            var u = Self.file, v = URLResourceValues()
            v.isExcludedFromBackup = true
            try u.setResourceValues(v)
            state = .ready
            note("BIELIK: gotowy")
        } catch {
            state = .failed(error.localizedDescription)
        }
    }

    func urlSession(_ s: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        guard let error else { return }
        if (error as? URLError)?.code == .cancelled { return }
        state = .failed(error.localizedDescription)
        note("BŁĄD: pobieranie Bielika, \(error.localizedDescription)")
    }
}
