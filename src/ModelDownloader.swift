import Foundation

struct ModelDownloadJob {
    let filename: String
    let destination: URL
    let minBytes: Int64
    let isOptional: Bool
    let candidateURLs: [URL]
}

/// Downloads ONLY the official Telegram TinyASR `en-fa.tzf` + `silero_vad.onnx` (+ optional `tinypar.tpar`)
/// directly from `https://dkaraush.github.io/tinyasr/models/` (with `.gz` auto-decompression).
final class ModelDownloader: NSObject, URLSessionDownloadDelegate {
    private var session: URLSession!
    private var activeTask: URLSessionDownloadTask?

    private var pendingJobs: [ModelDownloadJob] = []
    private var currentJob: ModelDownloadJob?
    private var currentCandidateQueue: [URL] = []
    private var currentSourceLabel: String = ""
    private var totalSteps: Int = 1
    private var currentStepIndex: Int = 0
    private var lastErrorMessage: String?
    private var cancelled = false
    private let lock = NSLock()

    var onProgress: ((DownloadProgressInfo) -> Void)?
    var onFinished: ((Result<Void, Error>) -> Void)?
    var onLog: ((String) -> Void)?

    override init() {
        super.init()
        let config = URLSessionConfiguration.default
        config.waitsForConnectivity = true
        config.timeoutIntervalForRequest = 35
        config.timeoutIntervalForResource = 7200
        self.session = URLSession(configuration: config, delegate: self, delegateQueue: nil)
    }

    func downloadRequiredFiles(
        modelsDir: URL,
        customEnFaURL: String
    ) {
        let fm = FileManager.default
        let vadURL = modelsDir.appendingPathComponent(TinyASRModelSpec.vadFilename)
        let asrURL = modelsDir.appendingPathComponent(TinyASRModelSpec.asrFilename)
        let paraURL = modelsDir.appendingPathComponent(TinyASRModelSpec.paraFilename)

        var jobs: [ModelDownloadJob] = []

        if !fileExistsValid(vadURL, minBytes: 200_000) {
            jobs.append(ModelDownloadJob(
                filename: TinyASRModelSpec.vadFilename,
                destination: vadURL,
                minBytes: 200_000,
                isOptional: false,
                candidateURLs: officialCandidates(for: TinyASRModelSpec.vadFilename, customURL: "")
            ))
        }

        if !fileExistsValid(asrURL, minBytes: 5_000_000) {
            jobs.append(ModelDownloadJob(
                filename: TinyASRModelSpec.asrFilename,
                destination: asrURL,
                minBytes: 5_000_000,
                isOptional: false,
                candidateURLs: officialCandidates(for: TinyASRModelSpec.asrFilename, customURL: customEnFaURL)
            ))
        }

        if !fileExistsValid(paraURL, minBytes: 50_000) {
            jobs.append(ModelDownloadJob(
                filename: TinyASRModelSpec.paraFilename,
                destination: paraURL,
                minBytes: 50_000,
                isOptional: true,
                candidateURLs: officialCandidates(for: TinyASRModelSpec.paraFilename, customURL: "")
            ))
        }

        if jobs.isEmpty {
            DispatchQueue.main.async { self.onFinished?(.success(())) }
            return
        }

        lock.lock()
        cancelled = false
        activeTask?.cancel()
        activeTask = nil
        pendingJobs = jobs
        totalSteps = jobs.count
        currentStepIndex = 0
        lastErrorMessage = nil
        lock.unlock()

        startNextJob()
    }

    func cancelDownload() {
        lock.lock()
        cancelled = true
        let task = activeTask
        activeTask = nil
        pendingJobs.removeAll()
        currentCandidateQueue.removeAll()
        currentJob = nil
        lock.unlock()
        task?.cancel()
    }

    private func fileExistsValid(_ url: URL, minBytes: Int64) -> Bool {
        let fm = FileManager.default
        guard fm.fileExists(atPath: url.path),
              let attrs = try? fm.attributesOfItem(atPath: url.path),
              let size = (attrs[.size] as? NSNumber)?.int64Value else {
            return false
        }
        return size >= minBytes
    }

    private func officialCandidates(for filename: String, customURL: String) -> [URL] {
        var urls: [URL] = []
        func add(_ s: String) {
            let trimmed = s.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty, let u = URL(string: trimmed), !urls.contains(u) {
                urls.append(u)
            }
        }

        if !customURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            add(customURL)
        }

        // Exact official model endpoints from dkaraush/tinyasr/web/index.html (BASE = "../models/")
        add("https://dkaraush.github.io/tinyasr/models/\(filename).gz")
        add("https://dkaraush.github.io/tinyasr/models/\(filename)")
        add("https://raw.githubusercontent.com/dkaraush/tinyasr/main/models/\(filename).gz")
        add("https://raw.githubusercontent.com/dkaraush/tinyasr/main/models/\(filename)")
        add("https://media.githubusercontent.com/media/dkaraush/tinyasr/main/models/\(filename).gz")
        add("https://media.githubusercontent.com/media/dkaraush/tinyasr/main/models/\(filename)")
        return urls
    }

    private func startNextJob() {
        lock.lock()
        if cancelled {
            lock.unlock()
            return
        }
        if pendingJobs.isEmpty {
            currentJob = nil
            lock.unlock()
            DispatchQueue.main.async {
                self.onFinished?(.success(()))
            }
            return
        }

        let job = pendingJobs.removeFirst()
        currentJob = job
        currentStepIndex += 1
        currentCandidateQueue = job.candidateURLs
        lastErrorMessage = nil
        lock.unlock()

        startNextCandidateForCurrentJob()
    }

    private func startNextCandidateForCurrentJob() {
        lock.lock()
        if cancelled {
            lock.unlock()
            return
        }
        guard let job = currentJob else {
            lock.unlock()
            return
        }
        if currentCandidateQueue.isEmpty {
            let isOpt = job.isOptional
            let errText = lastErrorMessage ?? "دانلود \(job.filename) ناموفق بود."
            lock.unlock()

            if isOpt {
                onLog?("Optional file \(job.filename) unavailable (\(errText)); skipping.")
                startNextJob()
            } else {
                let err = NSError(domain: "ModelDownloader", code: -1, userInfo: [NSLocalizedDescriptionKey: errText])
                DispatchQueue.main.async {
                    self.onFinished?(.failure(err))
                }
            }
            return
        }

        let url = currentCandidateQueue.removeFirst()
        currentSourceLabel = url.host ?? url.absoluteString
        let step = currentStepIndex
        let total = totalSteps
        let fname = job.filename

        var req = URLRequest(url: url)
        req.setValue("TinyASRDictate-macOS", forHTTPHeaderField: "User-Agent")
        let task = session.downloadTask(with: req)
        activeTask = task
        lock.unlock()

        onLog?("Downloading [\(step)/\(total)] \(fname) from \(url.absoluteString)")
        DispatchQueue.main.async {
            self.onProgress?(DownloadProgressInfo(
                currentFile: fname,
                stepIndex: step,
                totalSteps: total,
                fraction: 0,
                downloadedBytes: 0,
                totalBytes: 0,
                sourceDescription: self.currentSourceLabel
            ))
        }
        task.resume()
    }

    func urlSession(
        _ session: URLSession,
        downloadTask: URLSessionDownloadTask,
        didWriteData bytesWritten: Int64,
        totalBytesWritten: Int64,
        totalBytesExpectedToWrite: Int64
    ) {
        lock.lock()
        let fname = currentJob?.filename ?? ""
        let step = currentStepIndex
        let total = totalSteps
        let src = currentSourceLabel
        lock.unlock()

        let fraction: Double
        if totalBytesExpectedToWrite > 0 {
            fraction = min(1.0, max(0.0, Double(totalBytesWritten) / Double(totalBytesExpectedToWrite)))
        } else {
            fraction = 0
        }

        let info = DownloadProgressInfo(
            currentFile: fname,
            stepIndex: step,
            totalSteps: total,
            fraction: fraction,
            downloadedBytes: totalBytesWritten,
            totalBytes: totalBytesExpectedToWrite,
            sourceDescription: src
        )
        DispatchQueue.main.async {
            self.onProgress?(info)
        }
    }

    func urlSession(
        _ session: URLSession,
        downloadTask: URLSessionDownloadTask,
        didFinishDownloadingTo location: URL
    ) {
        if let http = downloadTask.response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
            lock.lock()
            lastErrorMessage = "HTTP \(http.statusCode) (\(currentSourceLabel))"
            activeTask = nil
            lock.unlock()
            startNextCandidateForCurrentJob()
            return
        }

        lock.lock()
        guard let job = currentJob else {
            lock.unlock()
            return
        }
        activeTask = nil
        lock.unlock()

        let fm = FileManager.default
        let rawSize = ((try? fm.attributesOfItem(atPath: location.path)[.size]) as? NSNumber)?.int64Value ?? 0

        // Check header bytes: detect gzip (0x1f 0x8b) or HTML error page
        var isGzip = false
        var looksLikeHTML = false
        if let fh = try? FileHandle(forReadingFrom: location) {
            let head = fh.readData(ofLength: 64)
            try? fh.close()
            if head.count >= 2 && head[0] == 0x1F && head[1] == 0x8B {
                isGzip = true
            } else if let s = String(data: head, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(),
                      (s.hasPrefix("<!doctype") || s.hasPrefix("<html") || s.hasPrefix("version https://git-lfs")) {
                looksLikeHTML = true
            }
        }

        if looksLikeHTML || rawSize < 10_000 {
            lock.lock()
            lastErrorMessage = "پاسخ نامعتبر از \(currentSourceLabel) برای \(job.filename)"
            lock.unlock()
            startNextCandidateForCurrentJob()
            return
        }

        do {
            try fm.createDirectory(at: job.destination.deletingLastPathComponent(), withIntermediateDirectories: true)
            let tempOut = job.destination.deletingLastPathComponent()
                .appendingPathComponent(".\(job.filename).tmp.\(UUID().uuidString)")
            defer { try? fm.removeItem(at: tempOut) }

            if isGzip {
                onLog?("Decompressing gzip \(job.filename)...")
                try gunzipFile(source: location, destination: tempOut)
            } else {
                try fm.copyItem(at: location, to: tempOut)
            }

            let finalSize = ((try? fm.attributesOfItem(atPath: tempOut.path)[.size]) as? NSNumber)?.int64Value ?? 0
            if finalSize < job.minBytes {
                lock.lock()
                lastErrorMessage = "حجم فایل \(job.filename) کمتر از حد مجاز است (\(finalSize) بایت)."
                lock.unlock()
                startNextCandidateForCurrentJob()
                return
            }

            if fm.fileExists(atPath: job.destination.path) {
                try fm.removeItem(at: job.destination)
            }
            try fm.moveItem(at: tempOut, to: job.destination)
            onLog?("Saved \(job.filename) (\(finalSize / 1024) KB)")

            startNextJob()
        } catch {
            lock.lock()
            lastErrorMessage = "خطا در ذخیره/استخراج \(job.filename): \(error.localizedDescription)"
            lock.unlock()
            startNextCandidateForCurrentJob()
        }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        guard let error = error else { return }
        if (error as NSError).code == NSURLErrorCancelled { return }

        lock.lock()
        let wasCancelled = cancelled
        lastErrorMessage = error.localizedDescription
        activeTask = nil
        lock.unlock()

        if !wasCancelled {
            startNextCandidateForCurrentJob()
        }
    }

    private func gunzipFile(source: URL, destination: URL) throws {
        FileManager.default.createFile(atPath: destination.path, contents: nil)
        let outHandle = try FileHandle(forWritingTo: destination)
        defer { try? outHandle.close() }

        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/usr/bin/gzip")
        proc.arguments = ["-dc", source.path]
        proc.standardOutput = outHandle

        let errPipe = Pipe()
        proc.standardError = errPipe

        try proc.run()
        proc.waitUntilExit()

        if proc.terminationStatus != 0 {
            let errData = errPipe.fileHandleForReading.readDataToEndOfFile()
            let errStr = String(data: errData, encoding: .utf8) ?? "gzip error"
            throw NSError(domain: "ModelDownloader", code: Int(proc.terminationStatus), userInfo: [NSLocalizedDescriptionKey: errStr])
        }
    }
}
