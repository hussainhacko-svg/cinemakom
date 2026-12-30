//
//  ParallelDownloader.swift
//  background_downloader
//
//  Cinemakom (patch AN, docs/DOWNLOADS.md §13.58): rewritten. Upstream kept
//  a download's ranges in memory and sent every message about them through
//  Dart and back, so nothing moved while the app was suspended, and an app
//  iOS had stopped lost the whole download. Here:
//  - Swift runs the ranges by itself: start, retry, pause, resume, join.
//  - The list of ranges is on disk ([RangeStore]) while the download runs,
//    because the transfers live in iOS's own process and outlive the app.
//  - A range that stops keeps its bytes in its own file beside the video
//    (`.<file name>.<n>.chunk<.ext>`), and the rest is asked for with a new
//    request, so it can use a fresh signed URL (URLSession's resume data
//    holds the old one).
//  To Dart it's one download, whose resume data is the list of ranges.
//

import Foundation
import UIKit
import os.log

let chunkGroup = "chunk"

/// Starts or resumes a [ParallelDownloadTask]
func scheduleParallelDownload(task: Task, notificationConfigJsonString: String?, resumeData: String) async -> Bool {
    if let old = ParallelDownloader.getDownload(for: task.taskId) {
        await old.discard()
    }
    let download = ParallelDownloader(task: task, notificationConfigJsonString: notificationConfigJsonString)
    ParallelDownloader.setDownload(download, for: task.taskId)
    if !resumeData.isEmpty {
        guard let data = resumeData.data(using: .utf8),
              let chunks = try? JSONDecoder().decode([Chunk].self, from: data)
        else {
            os_log("Could not decode the ranges of taskId %@", log: log, type: .error, task.taskId)
            ParallelDownloader.removeDownload(download)
            return false
        }
        if !chunks.isEmpty {
            await download.resume(chunks: chunks)
            return true
        }
        // no ranges were saved: from the start
    }
    await download.start()
    return true
}

/// Runs one download in ranges. The state is guarded by [lock]; updates to
/// Dart are posted in order from [posts], never while holding it.
public final class ParallelDownloader {
    private enum Phase { case starting, running, stopping, finished }

    // MARK: The running downloads

    private static let registryLock = NSRecursiveLock()
    private static var downloads: [String: ParallelDownloader] = [:]
    private static var restored = false
    private static let posts = DispatchQueue(label: "com.bbflight.background_downloader.ranges.posts")
    private static let joins = DispatchQueue(label: "com.bbflight.background_downloader.ranges.joins", qos: .userInitiated)

    static func getDownload(for taskId: String) -> ParallelDownloader? {
        restore()
        return registryLock.withLock { downloads[taskId] }
    }

    static func setDownload(_ download: ParallelDownloader, for taskId: String) {
        registryLock.withLock { downloads[taskId] = download }
    }

    static func removeDownload(_ download: ParallelDownloader) {
        registryLock.withLock {
            if downloads[download.taskId] === download {
                downloads.removeValue(forKey: download.taskId)
            }
        }
    }

    static func allDownloads(group: String? = nil) -> [ParallelDownloader] {
        restore()
        return registryLock.withLock {
            downloads.values.filter { group == nil || $0.parentTask.group == group }
        }
    }

    static func allTasks(group: String? = nil) -> [Task] {
        allDownloads(group: group).map { $0.parentTask }
    }

    /// Brings back the downloads that ran when the app was stopped, once per
    /// launch, before anything asks for them
    static func restore() {
        let first = registryLock.withLock { () -> Bool in
            if restored { return false }
            restored = true
            for saved in RangeStore.all() where downloads[saved.task.taskId] == nil {
                let download = ParallelDownloader(task: saved.task, notificationConfigJsonString: saved.notificationConfig)
                download.chunks = saved.chunks
                download.phase = .running
                downloads[saved.task.taskId] = download
                os_log("Restored taskId %@ with %d ranges", log: log, type: .info, saved.task.taskId, saved.chunks.count)
            }
            return true
        }
        guard first else { return }
        // Opening the session delivers what ended while the app was away.
        // Then: a range nothing is transferring starts again
        _Concurrency.Task {
            UrlSessionDelegate.createUrlSession()
            try? await _Concurrency.Task.sleep(nanoseconds: 3_000_000_000)
            let running = await rangeTasks()
            for (transfer, meta) in running
            where registryLock.withLock({ downloads[meta.parentTaskId] }) == nil {
                transfer.cancel() // its download is gone
            }
            for download in registryLock.withLock({ Array(downloads.values) }) {
                await download.reconcile(live: running.filter { $0.1.parentTaskId == download.taskId })
            }
        }
    }

    /// The transfers of every range in the session
    private static func rangeTasks() async -> [(URLSessionTask, RangeMeta)] {
        await UrlSessionDelegate.getAllUrlSessionTasks(group: chunkGroup).compactMap {
            guard $0.state != .completed, let task = getTaskFrom(urlSessionTask: $0),
                  let meta = RangeMeta(task) else { return nil }
            return ($0, meta)
        }
    }

    /// Calls [done] on the main thread when every join and update that is
    /// under way has ended: iOS may suspend the app right after
    static func whenSettled(_ done: @escaping () -> Void) {
        joins.async { posts.async { DispatchQueue.main.async(execute: done) } }
    }

    // MARK: State

    let taskId: String
    private let notificationConfigJsonString: String?
    private let lock = NSRecursiveLock()
    private var phase = Phase.starting
    private var pauseRequested = false
    private var saidRunning = false
    private var _parentTask: Task
    private var chunks: [Chunk] = []
    private var liveBytes: [String: Int64] = [:] // of the running transfer, by chunk
    private var retries: [String: DispatchWorkItem] = [:]

    var parentTask: Task { lock.withLock { _parentTask } }

    init(task: Task, notificationConfigJsonString: String?) {
        taskId = task.taskId
        _parentTask = task
        self.notificationConfigJsonString = notificationConfigJsonString
    }

    // MARK: Start and resume

    /// Asks the server for the size, then starts the ranges
    fileprivate func start() async {
        let awake = Awake()
        defer { awake.end() }
        await refreshUrl()
        let task = parentTask
        guard let url = validateUrl(task) else {
            return failToStart(TaskException(type: .url, description: "Invalid url"))
        }
        // The CDN refuses HEAD and never sends Accept-Ranges: one byte, and
        // the size from Content-Range
        var request = URLRequest(url: url)
        task.headers.forEach { request.setValue($1, forHTTPHeaderField: $0) }
        request.setValue("bytes=0-0", forHTTPHeaderField: "Range")
        request.allowsCellularAccess = !taskRequiresWiFi(task: task)
        let session = UrlSessionDelegate.createConfiguredForegroundSession()
        let answer: (HTTPURLResponse?, Error?) = await withCheckedContinuation { continuation in
            session.downloadTask(with: request) { _, response, error in
                continuation.resume(returning: (response as? HTTPURLResponse, error))
            }.resume()
            session.finishTasksAndInvalidate()
        }
        guard let response = answer.0, answer.1 == nil else {
            return failToStart(TaskException(type: .connection, description: answer.1?.localizedDescription ?? "No answer"))
        }
        guard response.statusCode == 206,
              let range = response.value(forHTTPHeaderField: "Content-Range"),
              let size = Int64(range.split(separator: "/").last ?? ""), size > 0
        else {
            if response.statusCode == 200 || response.statusCode == 206 {
                return failToStart(TaskException(type: .general, description: "The server does not accept ranges"))
            }
            return failToStart(TaskException(type: .httpResponse, httpResponseCode: response.statusCode,
                                             description: HTTPURLResponse.localizedString(forStatusCode: response.statusCode)))
        }
        extractContentType(responseHeaders: response.allHeaderFields, task: task)
        let count = Int64(max(1, task.chunks ?? 1) * max(1, task.urls?.count ?? 1))
        // the join needs room for one more range
        if insufficientSpace(contentLength: size + size / count) {
            return failToStart(TaskException(type: .fileSystem, description: "Insufficient space to store the file to be downloaded for taskId \(taskId)"))
        }
        let made = Chunk.split(task, size: size, count: count)
        made.forEach { $0.removeFile() }
        await run(made)
    }

    fileprivate func resume(chunks saved: [Chunk]) async {
        let awake = Awake()
        defer { awake.end() }
        await refreshUrl()
        Chunk.checkFiles(saved, of: parentTask)
        let left = saved.reduce(Int64(0)) { $0 + $1.size - $1.savedBytes }
        if left > 0 && insufficientSpace(contentLength: left + (saved.first?.size ?? 0)) {
            lock.withLock { chunks = saved }
            return finishFailed(TaskException(type: .fileSystem, description: "Insufficient space to store the file to be downloaded for taskId \(taskId)"))
        }
        await run(saved)
    }

    private func run(_ list: [Chunk]) async {
        let pauseNow = lock.withLock { () -> Bool? in
            guard phase == .starting else { return nil } // canceled meanwhile
            chunks = list
            phase = .running
            if pauseRequested { return true }
            save() // before the transfers, so none is ever without its list
            for chunk in chunks { startTransfer(chunk) }
            save()
            return false
        }
        guard let pauseNow = pauseNow else { return }
        let task = parentTask
        Self.posts.async { processCanResume(task: task, taskCanResume: true) }
        if pauseNow {
            _ = await pauseTask()
        } else {
            joinIfComplete()
        }
    }

    /// A fresh signed URL (the app's `onAuth`), as before every run. Goes on
    /// with the URL it has when Dart doesn't answer
    private func refreshUrl() async {
        let task = parentTask
        guard task.options?.auth != nil || task.options?.hasOnStartCallback() == true else { return }
        let fresh: Task? = await withCheckedContinuation { continuation in
            let once = Once()
            _Concurrency.Task {
                let (modified, _) = await UrlSessionDelegate.instance.getModifiedTask(task: task)
                once.run { continuation.resume(returning: modified) }
            }
            DispatchQueue.global().asyncAfter(deadline: .now() + 20) {
                once.run { continuation.resume(returning: nil) }
            }
        }
        guard let fresh = fresh else { return }
        lock.withLock {
            _parentTask.url = fresh.url
            _parentTask.urls = fresh.urls
            _parentTask.headers = fresh.headers
        }
    }

    /// After a launch: starts each range that isn't done and that no
    /// transfer in the session ([live]) is working on
    private func reconcile(live: [(URLSessionTask, RangeMeta)]) async {
        let idle = lock.withLock { () -> [Chunk] in
            guard phase == .running else { return [] }
            return chunks.filter { chunk in
                !chunk.isComplete && retries[chunk.id] == nil
                    && !live.contains { $0.1.chunkId == chunk.id && $0.1.from == chunk.nextByte }
            }
        }
        if !idle.isEmpty {
            await refreshUrl()
            lock.withLock {
                guard phase == .running else { return }
                for chunk in idle where !chunk.isComplete && retries[chunk.id] == nil {
                    startTransfer(chunk)
                }
                save()
            }
        }
        joinIfComplete()
    }

    /// Asks for what's left of [chunk]. Call with [lock] held
    private func startTransfer(_ chunk: Chunk) {
        guard phase == .running, !chunk.isComplete else { return }
        UrlSessionDelegate.createUrlSession()
        guard let session = UrlSessionDelegate.urlSession, let url = validateUrl(_parentTask) else { return }
        chunk.status = .enqueued
        chunk.attempt += 1
        liveBytes[chunk.id] = 0
        let from = chunk.nextByte
        let transfer: URLSessionDownloadTask
        if let resumeData = chunk.takeResumeData() {
            transfer = session.downloadTask(withResumeData: resumeData)
        } else {
            var request = URLRequest(url: url)
            _parentTask.headers.forEach { request.setValue($1, forHTTPHeaderField: $0) }
            request.setValue("bytes=\(from)-\(chunk.toByte)", forHTTPHeaderField: "Range")
            request.allowsCellularAccess = !taskRequiresWiFi(task: _parentTask)
            transfer = session.downloadTask(with: request)
        }
        // no options: the URL was refreshed already, and the delegate would
        // ask Dart again for each transfer
        transfer.taskDescription = jsonStringFor(task: chunk.transferTask(url: _parentTask.url, from: from))
        transfer.priority = 1 - Float(_parentTask.priority) / 10
        transfer.resume()
    }

    // MARK: What the session says about a range

    /// The download and range of [task], a transfer's; nil when it's over
    private static func find(_ task: Task) -> (ParallelDownloader, Chunk, RangeMeta)? {
        guard let meta = RangeMeta(task), let download = getDownload(for: meta.parentTaskId),
              let chunk = download.lock.withLock({ download.chunks.first { $0.id == meta.chunkId } })
        else { return nil }
        return (download, chunk, meta)
    }

    static func transferProgress(task: Task, statusCode: Int?, bytes: Int64) {
        guard statusCode == nil || statusCode == 206, let (download, chunk, meta) = find(task) else { return }
        download.progress(chunk, meta, bytes)
    }

    private func progress(_ chunk: Chunk, _ meta: RangeMeta, _ bytes: Int64) {
        let update = lock.withLock { () -> (task: Task, total: Int64, done: Int64, first: Bool)? in
            guard phase == .running, !chunk.isComplete, meta.from == chunk.nextByte else { return nil }
            liveBytes[chunk.id] = bytes
            chunk.status = .running
            chunk.triesUsed = bytes > 0 ? 0 : chunk.triesUsed // patch AE's rule
            let first = !saidRunning
            saidRunning = true
            return (_parentTask, totalBytes, bytesDone, first)
        }
        guard let update = update else { return }
        BDPlugin.propertyLock.withLock {
            BDPlugin.remainingBytesToDownload[taskId] = max(0, update.total - update.done)
        }
        Self.posts.async { [self] in
            if update.first {
                processStatusUpdate(task: update.task, status: .running)
                notify(.running)
            }
            // not once it has ended
            guard lock.withLock({ phase == .running }) else { return }
            updateProgress(task: update.task, totalBytesExpected: update.total, totalBytesDone: update.done)
        }
    }

    private var totalBytes: Int64 { chunks.reduce(0) { $0 + $1.size } }
    private var bytesDone: Int64 {
        chunks.reduce(0) { $0 + $1.savedBytes + ($1.isComplete ? 0 : liveBytes[$1.id] ?? 0) }
    }

    /// Whether [meta]'s transfer is [chunk]'s last one. Later than the list
    /// says: the app was killed between starting it and saving that
    private func isCurrent(_ meta: RangeMeta, _ chunk: Chunk) -> Bool {
        meta.attempt >= chunk.attempt
    }

    /// A transfer ended with an answer, whose body is at [location] until
    /// this returns
    static func transferFinished(task: Task, response: HTTPURLResponse, location: URL) {
        guard let (download, chunk, meta) = find(task) else { return }
        download.finished(chunk, meta, response, location)
    }

    private func finished(_ chunk: Chunk, _ meta: RangeMeta, _ response: HTTPURLResponse, _ location: URL) {
        lock.lock()
        // The range, not the attempt: one that ended while the app was away
        // may be heard after another took its place
        guard phase == .running || phase == .stopping, !chunk.isComplete, meta.from == chunk.nextByte else {
            lock.unlock()
            return
        }
        guard response.statusCode == 206 else {
            let current = isCurrent(meta, chunk)
            lock.unlock()
            if current {
                failed(chunk, TaskException(
                    type: .httpResponse, httpResponseCode: response.statusCode,
                    description: HTTPURLResponse.localizedString(forStatusCode: response.statusCode)))
            }
            return
        }
        let expected = chunk.toByte - meta.from + 1
        var problem: TaskException?
        do {
            let size = try fileSize(location)
            if size == expected {
                try chunk.absorb(location, bytes: size)
                liveBytes[chunk.id] = 0
                chunk.status = .complete
                save()
            } else {
                problem = TaskException(type: .connection, description: "Range of \(size) bytes instead of \(expected)")
            }
        } catch {
            problem = fileProblem(error)
        }
        let superseded = meta.attempt != chunk.attempt
        lock.unlock()
        if let problem = problem {
            failed(chunk, problem)
        } else {
            if superseded { cancelTransfers(of: chunk.id) }
            joinIfComplete()
        }
    }

    /// A transfer ended without an answer: the network, or iOS stopped it
    /// (the app was swiped away)
    static func transferFailed(task: Task, error: NSError) {
        guard let (download, chunk, meta) = find(task) else { return }
        let stopped = download.lock.withLock { () -> Bool? in
            guard download.phase == .running, !chunk.isComplete,
                  download.isCurrent(meta, chunk), meta.from == chunk.nextByte else { return nil }
            chunk.keep(error.userInfo[NSURLSessionDownloadTaskResumeData] as? Data)
            download.liveBytes[chunk.id] = 0
            download.save()
            return error.code == NSURLErrorCancelled
        }
        guard let stopped = stopped else { return } // ours, or an old one
        if chunk.isComplete {
            download.joinIfComplete()
        } else if stopped {
            download.retry(chunk, after: 0)
        } else {
            download.failed(chunk, diskIsFull(error)
                ? fileProblem(error)
                : TaskException(type: .connection, description: error.localizedDescription))
        }
    }

    /// Tries [chunk] again, or ends the download with its bytes kept
    private func failed(_ chunk: Chunk, _ exception: TaskException) {
        let code = exception.httpResponseCode
        // an answer a retry can't change (F1's rule): the app acts on it
        let final = (400..<500).contains(code) && code != 408 && code != 429 || code == 503
            || exception.type == .fileSystem
        let wait = lock.withLock { () -> Double? in
            guard !final, chunk.triesUsed < _parentTask.retries else { return nil }
            chunk.triesUsed += 1
            return Double(2 << min(chunk.triesUsed - 1, 8))
        }
        os_log("Range %@ of taskId %@ failed (%d %@), %@", log: log, type: .info, chunk.id, taskId, code,
               exception.description, wait.map { "retry in \($0) s" } ?? "no retry")
        if let wait = wait {
            return retry(chunk, after: wait)
        }
        guard lock.withLock({ () -> Bool in
            guard phase == .running else { return false }
            phase = .stopping
            return true
        }) else { return }
        _Concurrency.Task {
            await self.stopTransfers()
            guard self.lock.withLock({ self.phase == .stopping }) else { return } // canceled meanwhile
            self.finishFailed(exception)
        }
    }

    private func retry(_ chunk: Chunk, after seconds: Double) {
        // awake, so a short wait isn't cut by iOS suspending the app; when
        // iOS takes that back the range starts at once
        let awake = Awake()
        var item: DispatchWorkItem!
        item = DispatchWorkItem { [self] in
            guard lock.withLock({ retries[chunk.id] === item && phase == .running }) else { return awake.end() }
            _Concurrency.Task {
                await self.refreshUrl()
                self.lock.withLock {
                    guard self.retries[chunk.id] === item else { return }
                    self.retries.removeValue(forKey: chunk.id)
                    self.startTransfer(chunk)
                    self.save()
                }
                awake.end()
            }
        }
        let scheduled = lock.withLock { () -> Bool in
            guard phase == .running else { return false }
            retries[chunk.id] = item
            return true
        }
        guard scheduled else { return awake.end() }
        awake.onExpiry = { [weak self] in
            guard let self = self else { return }
            self.lock.withLock {
                guard self.retries[chunk.id] === item else { return }
                self.retries.removeValue(forKey: chunk.id)
                self.startTransfer(chunk)
                self.save()
            }
        }
        DispatchQueue.global().asyncAfter(deadline: .now() + seconds, execute: item)
    }

    // MARK: Pause, cancel, end

    /// Pauses every range, then says so with their bytes saved
    func pauseTask() async -> Bool {
        let stop = lock.withLock { () -> Bool? in
            switch phase {
            case .starting:
                pauseRequested = true // [run] pauses once the ranges are known
                return true
            case .running:
                // every range done: it ends as its join says
                if chunks.allSatisfy({ $0.isComplete }) { return true }
                phase = .stopping
                return nil
            case .stopping: return true
            case .finished: return false
            }
        }
        if let stop = stop { return stop }
        await stopTransfers()
        guard lock.withLock({ phase == .stopping }) else { return false } // canceled meanwhile
        if lock.withLock({ chunks.allSatisfy { $0.isComplete } }) {
            lock.withLock { phase = .running }
            joinIfComplete()
            return true
        }
        guard postResumeData(status: .paused) else { return false }
        end(.paused)
        return true
    }

    /// Stops every transfer, its bytes added to its range's file
    private func stopTransfers() async {
        lock.withLock {
            retries.values.forEach { $0.cancel() }
            retries.removeAll()
        }
        for (transfer, meta) in await Self.rangeTasks() where meta.parentTaskId == taskId {
            guard let download = transfer as? URLSessionDownloadTask else { continue }
            let data = await download.cancelByProducingResumeData()
            lock.withLock {
                guard phase == .stopping, let chunk = chunks.first(where: { $0.id == meta.chunkId }),
                      !chunk.isComplete, meta.from == chunk.nextByte else { return }
                chunk.keep(data)
            }
        }
        // a transfer that had just ended is still being told about
        if let queue = UrlSessionDelegate.urlSession?.delegateQueue {
            await withCheckedContinuation { continuation in
                queue.addOperation { continuation.resume() }
            }
        }
        lock.withLock {
            liveBytes.removeAll()
            save()
        }
    }

    private func cancelTransfers(of chunkId: String? = nil) {
        _Concurrency.Task {
            for (transfer, meta) in await Self.rangeTasks()
            where meta.parentTaskId == taskId && (chunkId == nil || meta.chunkId == chunkId) {
                transfer.cancel()
            }
        }
    }

    private func postResumeData(status: TaskStatus) -> Bool {
        let (task, json) = lock.withLock { () -> (Task, String?) in
            for chunk in chunks where !chunk.isComplete { chunk.status = .paused }
            return (_parentTask, (try? JSONEncoder().encode(chunks)).flatMap { String(data: $0, encoding: .utf8) })
        }
        guard let json = json else {
            finishFailed(TaskException(type: .resume, description: "Could not save the ranges"), withData: false)
            return false
        }
        Self.posts.async { _ = processResumeData(task: task, resumeDataString: json) }
        return true
    }

    func cancelTask() {
        guard close() else { return }
        let files = lock.withLock { chunks }
        cancelTransfers()
        files.forEach { $0.removeFile() }
        end(.canceled)
    }

    /// Ends it without a word to Dart: the same task starts again
    fileprivate func discard() async {
        guard close() else { return }
        for (transfer, meta) in await Self.rangeTasks() where meta.parentTaskId == taskId {
            transfer.cancel()
        }
        end(nil)
    }

    private func close() -> Bool {
        lock.withLock {
            guard phase != .finished else { return false }
            phase = .finished
            retries.values.forEach { $0.cancel() }
            retries.removeAll()
            return true
        }
    }

    /// Before any range exists: Dart's own retries may start it again
    private func failToStart(_ exception: TaskException) {
        guard close() else { return }
        end(exception.httpResponseCode == 404 ? .notFound : .failed, exception)
    }

    private func finishFailed(_ exception: TaskException, withData: Bool = true) {
        // the ranges had the retries
        lock.withLock { _parentTask.retriesRemaining = 0 }
        if withData && !postResumeData(status: .failed) { return }
        end(exception.httpResponseCode == 404 ? .notFound : .failed, exception)
    }

    private func end(_ status: TaskStatus?, _ exception: TaskException? = nil) {
        lock.withLock { phase = .finished }
        Self.removeDownload(self)
        let task = parentTask
        Self.posts.async { [self] in
            let (mimeType, charSet) = BDPlugin.propertyLock.withLock { () -> (String?, String?) in
                BDPlugin.progressInfo.removeValue(forKey: taskId)
                BDPlugin.remainingBytesToDownload.removeValue(forKey: taskId)
                return (BDPlugin.mimeTypes.removeValue(forKey: taskId), BDPlugin.charSets.removeValue(forKey: taskId))
            }
            if let status = status {
                let code: Int? = status == .complete ? 206 : status == .notFound ? 404 : nil
                processStatusUpdate(task: task, status: status, taskException: exception,
                                    responseStatusCode: code, mimeType: mimeType, charSet: charSet)
                if status != .failed || task.retriesRemaining == 0 {
                    notify(notificationTypeForTaskStatus(status: status))
                }
            }
            // Only now that Dart has the ranges: a kill in between loses
            // nothing. Not when the same download has started again
            Self.registryLock.withLock {
                if Self.downloads[taskId] == nil { RangeStore.remove(taskId) }
            }
            // not for a discard: its successor has the slot
            if status != nil {
                _Concurrency.Task { await BDPlugin.currentHoldingQueue()?.taskFinished(task) }
            }
        }
    }

    private func notify(_ type: NotificationType) {
        guard let json = notificationConfigJsonString, let config = notificationConfigFrom(jsonString: json) else { return }
        updateNotification(task: parentTask, notificationType: type, notificationConfig: config)
    }

    /// Call with [lock] held
    private func save() {
        guard phase != .finished else { return }
        RangeStore.save(SavedDownload(task: _parentTask, notificationConfig: notificationConfigJsonString, chunks: chunks))
    }

    // MARK: The join

    private func joinIfComplete() {
        let start = lock.withLock { () -> Bool in
            guard phase == .running, !chunks.isEmpty, chunks.allSatisfy({ $0.isComplete }), !joining else { return false }
            joining = true
            return true
        }
        guard start else { return }
        let awake = Awake()
        Self.joins.async { [self] in
            defer { awake.end() }
            do {
                try join()
                guard lock.withLock({ phase == .running }) else { return }
                os_log("Finished task with id %@", log: log, type: .info, taskId)
                end(.complete)
            } catch {
                os_log("Could not join taskId %@: %@", log: log, type: .error, taskId, error.localizedDescription)
                guard lock.withLock({ phase == .running }) else { return }
                // the ranges stay: a retry joins them from where this stopped
                finishFailed(fileProblem(error))
            }
        }
    }
    private var joining = false

    /// Appends each range to the first one's file, then gives it its name:
    /// the video is never there half done, and a join cut short goes on
    private func join() throws {
        let (task, list) = lock.withLock { (_parentTask, chunks.sorted { $0.fromByte < $1.fromByte }) }
        let files = FileManager.default
        guard let path = getFilePath(for: task), let base = list.first?.file else {
            throw RangeError("no path for the file")
        }
        let target = URL(fileURLWithPath: path)
        let total = list.last!.toByte + 1
        if !files.fileExists(atPath: base.path), (try? fileSize(target)) == total { return } // stopped after the rename
        let output = try FileHandle(forUpdating: base)
        defer { try? output.close() }
        for chunk in list.dropFirst() {
            let size = Int64(try output.seekToEnd())
            guard let file = chunk.file else { throw RangeError("no path for a range") }
            if !files.fileExists(atPath: file.path) {
                guard size > chunk.toByte else { throw RangeError("a range's file is gone") }
                continue // appended before the join was cut short
            }
            guard size >= chunk.fromByte else { throw RangeError("a range's file is short") }
            try output.truncate(atOffset: UInt64(chunk.fromByte))
            try append(file, bytes: chunk.size, to: output)
            try output.synchronize()
            try files.removeItem(at: file)
        }
        guard Int64(try output.seekToEnd()) == total else { throw RangeError("the joined file has the wrong size") }
        try output.close()
        guard lock.withLock({ phase == .running }) else { return } // canceled
        if files.fileExists(atPath: path) { try files.removeItem(at: target) }
        try files.moveItem(at: base, to: target)
        if UserDefaults.standard.bool(forKey: BDPlugin.keyConfigExcludeFromCloudBackup) {
            var excluded = target
            try? excluded.setCloudBackup(exclude: true)
        }
    }
}

// MARK: - A range

/// One range of a download. Its JSON has the fields the Dart `Chunk` reads,
/// and Swift's own
final class Chunk: Codable {
    let parentTaskId: String
    let url: String
    let filename: String
    let fromByte: Int64
    let toByte: Int64
    let task: Task
    var status = TaskStatus.enqueued
    var progress = 0.0
    /// Bytes in its file, from [fromByte] on
    private(set) var savedBytes: Int64 = 0
    /// URLSession's own, only when its partial file couldn't be taken
    private var resumeData: String?
    var attempt = 0
    var triesUsed = 0

    var id: String { task.taskId }
    var size: Int64 { toByte - fromByte + 1 }
    var nextByte: Int64 { fromByte + savedBytes }
    var isComplete: Bool { savedBytes == size }
    var file: URL? { getFilePath(for: task).map { URL(fileURLWithPath: $0) } }

    private init(parent: Task, index: Int, from: Int64, to: Int64) {
        parentTaskId = parent.taskId
        url = parent.url
        fromByte = from
        toByte = to
        let ext = (parent.filename as NSString).pathExtension
        filename = ".\(parent.filename).\(index).chunk" + (ext.isEmpty ? "" : ".\(ext)")
        task = Task(url: parent.url, filename: filename,
                    headers: parent.headers.merging(["Range": "bytes=\(from)-\(to)"]) { $1 },
                    directory: parent.directory, baseDirectory: parent.baseDirectory, group: chunkGroup,
                    updates: Updates.none.rawValue, requiresWiFi: parent.requiresWiFi, retries: parent.retries,
                    retriesRemaining: parent.retries, allowPause: true, priority: parent.priority,
                    metaData: RangeMeta.json(parent: parent.taskId, parentMetaData: parent.metaData, from: from, to: to, attempt: 0),
                    taskType: "DownloadTask")
    }

    static func split(_ parent: Task, size: Int64, count: Int64) -> [Chunk] {
        let count = min(max(1, count), size)
        var from: Int64 = 0
        return (0..<count).map { i in
            let length = size / count + (i < size % count ? 1 : 0)
            defer { from += length }
            return Chunk(parent: parent, index: Int(i), from: from, to: from + length - 1)
        }
    }

    /// The task a transfer carries: which bytes it was sent for
    func transferTask(url: String, from: Int64) -> Task {
        let parentMeta = RangeMeta(task)?.parentMetaData ?? ""
        return task.copyWith(url: url, headers: [:], metaData: RangeMeta.json(
            parent: parentTaskId, parentMetaData: parentMeta, from: from, to: toByte, attempt: attempt))
    }

    /// Moves [bytes] bytes of [source] to the end of the range's file
    func absorb(_ source: URL, bytes: Int64) throws {
        guard let file = file, bytes > 0, nextByte + bytes - 1 <= toByte else { throw RangeError("bytes past the range") }
        let files = FileManager.default
        if savedBytes == 0 {
            try files.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            if files.fileExists(atPath: file.path) { try files.removeItem(at: file) }
            try files.moveItem(at: source, to: file)
            let handle = try FileHandle(forUpdating: file)
            defer { try? handle.close() }
            try handle.truncate(atOffset: UInt64(bytes))
        } else {
            let handle = try FileHandle(forUpdating: file)
            defer { try? handle.close() }
            try handle.truncate(atOffset: UInt64(savedBytes))
            try append(source, bytes: bytes, to: handle)
            try handle.synchronize()
            try? files.removeItem(at: source)
        }
        savedBytes += bytes
        progress = Double(savedBytes) / Double(size)
        resumeData = nil
        if isComplete { status = .complete }
    }

    /// Keeps the bytes of a stopped transfer: out of URLSession's partial
    /// file, or failing that through its resume data
    func keep(_ data: Data?) {
        guard let data = data else { return }
        if let (partial, bytes) = PartialFile.find(in: data), bytes > 0, (try? absorb(partial, bytes: bytes)) != nil {
            return
        }
        os_log("Range %@: its partial file wasn't taken, its resume data is kept", log: log, type: .info, id)
        resumeData = data.base64EncodedString()
    }

    func takeResumeData() -> Data? {
        defer { resumeData = nil }
        return resumeData.flatMap { Data(base64Encoded: $0) }
    }

    /// After a pause or a launch: a range whose file is gone or short
    /// (deleted by hand) starts over. Not one that a join cut short had
    /// appended to the first range's file, or given its name already
    static func checkFiles(_ chunks: [Chunk], of parent: Task) {
        let list = chunks.sorted { $0.fromByte < $1.fromByte }
        guard let first = list.first, let last = list.last else { return }
        let joined = first.file.flatMap { try? fileSize($0) }
        if joined == nil, list.allSatisfy({ $0.isComplete }), let path = getFilePath(for: parent),
           (try? fileSize(URL(fileURLWithPath: path))) == last.toByte + 1 { return }
        for chunk in list where chunk.savedBytes > 0 {
            if let onDisk = chunk.file.flatMap({ try? fileSize($0) }), onDisk >= chunk.savedBytes { continue }
            if chunk !== first, chunk.isComplete, let joined = joined, joined > chunk.toByte { continue }
            chunk.savedBytes = 0
            chunk.progress = 0
            chunk.status = .paused
        }
    }

    func removeFile() {
        if let file = file { try? FileManager.default.removeItem(at: file) }
    }
}

/// What a range's transfer says about itself, in its task's metadata (the
/// app reads the parent out of it too, `refreshKey`)
private struct RangeMeta {
    let parentTaskId: String
    let parentMetaData: String
    let chunkId: String
    let from: Int64
    let attempt: Int

    init?(_ task: Task) {
        guard let data = task.metaData.data(using: .utf8),
              let map = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let parent = map["parentTaskId"] as? String, let from = map["from"] as? NSNumber
        else { return nil }
        parentTaskId = parent
        parentMetaData = map["parentMetaData"] as? String ?? ""
        chunkId = task.taskId
        self.from = from.int64Value
        attempt = (map["attempt"] as? NSNumber)?.intValue ?? 0
    }

    static func json(parent: String, parentMetaData: String, from: Int64, to: Int64, attempt: Int) -> String {
        let map: [String: Any] = ["parentTaskId": parent, "parentMetaData": parentMetaData,
                                  "from": from, "to": to, "attempt": attempt]
        return (try? JSONSerialization.data(withJSONObject: map)).flatMap { String(data: $0, encoding: .utf8) } ?? ""
    }
}

/// URLSession's partial file, named in its resume data (an archived
/// dictionary)
private enum PartialFile {
    static func find(in resumeData: Data) -> (URL, Int64)? {
        guard let archive = try? NSKeyedUnarchiver(forReadingFrom: resumeData) else { return nil }
        archive.requiresSecureCoding = false
        guard let map = archive.decodeObject(forKey: "NSKeyedArchiveRootObjectKey") as? [String: Any],
              let bytes = (map["NSURLSessionResumeBytesReceived"] as? NSNumber)?.int64Value,
              let name = map["NSURLSessionResumeInfoTempFileName"] as? String
        else { return nil }
        let last = (name as NSString).lastPathComponent
        let session = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("com.apple.nsurlsessiond/Downloads")
        let places = [
            session.appendingPathComponent(Bundle.main.bundleIdentifier ?? "").appendingPathComponent(last),
            session.appendingPathComponent(last),
            FileManager.default.temporaryDirectory.appendingPathComponent(last),
        ]
        guard let file = places.first(where: { ((try? fileSize($0)) ?? -1) >= bytes }) else { return nil }
        return (file, bytes)
    }
}

// MARK: - Saved while it runs

private struct SavedDownload: Codable {
    let task: Task
    let notificationConfig: String?
    let chunks: [Chunk]
}

/// One JSON file a running download, in Application Support
private enum RangeStore {
    private static let folder: URL? = {
        guard let support = try? FileManager.default.url(
            for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
        else { return nil }
        let folder = support.appendingPathComponent("background_downloader_ranges", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }()

    private static func file(_ taskId: String) -> URL? {
        let name = Data(taskId.utf8).map { String(format: "%02x", $0) }.joined()
        return folder?.appendingPathComponent("\(name).json")
    }

    static func save(_ download: SavedDownload) {
        guard let file = file(download.task.taskId) else { return }
        do {
            try JSONEncoder().encode(download).write(to: file, options: .atomic)
        } catch {
            os_log("Could not save the ranges of taskId %@: %@", log: log, type: .error, download.task.taskId, error.localizedDescription)
        }
    }

    static func remove(_ taskId: String) {
        if let file = file(taskId) { try? FileManager.default.removeItem(at: file) }
    }

    static func all() -> [SavedDownload] {
        guard let folder = folder,
              let files = try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
        else { return [] }
        return files.compactMap { file in
            guard let data = try? Data(contentsOf: file),
                  let saved = try? JSONDecoder().decode(SavedDownload.self, from: data) else { return nil }
            Chunk.checkFiles(saved.chunks, of: saved.task)
            return saved
        }
    }
}

// MARK: - Helpers

private struct RangeError: LocalizedError {
    let errorDescription: String?
    init(_ description: String) { errorDescription = description }
}

private func diskIsFull(_ error: Error) -> Bool {
    let e = error as NSError
    return e.domain == NSCocoaErrorDomain && e.code == NSFileWriteOutOfSpaceError
        || e.domain == NSPOSIXErrorDomain && e.code == Int(ENOSPC)
        || (e.userInfo[NSUnderlyingErrorKey] as? Error).map(diskIsFull) ?? false
}

/// In words the app knows ("No space left": Not enough space)
private func fileProblem(_ error: Error) -> TaskException {
    TaskException(type: .fileSystem, description: diskIsFull(error)
        ? "No space left on device"
        : "File operation failed: \(error.localizedDescription)")
}

private func fileSize(_ url: URL) throws -> Int64 {
    (try FileManager.default.attributesOfItem(atPath: url.path)[.size] as? NSNumber)?.int64Value ?? 0
}

private func append(_ source: URL, bytes: Int64, to output: FileHandle) throws {
    let input = try FileHandle(forReadingFrom: source)
    defer { try? input.close() }
    var left = bytes
    while left > 0 {
        try autoreleasepool {
            guard let data = try input.read(upToCount: Int(min(left, 1 << 20))), !data.isEmpty else {
                throw RangeError("a file is shorter than it was")
            }
            try output.write(contentsOf: data)
            left -= Int64(data.count)
        }
    }
}

/// Runs only the first block it's given
private final class Once {
    private let lock = NSLock()
    private var done = false
    func run(_ block: () -> Void) {
        let first = lock.withLock { () -> Bool in
            defer { done = true }
            return !done
        }
        if first { block() }
    }
}

/// Keeps the app running a little longer in the background
private final class Awake {
    var onExpiry: (() -> Void)?
    private var id = UIBackgroundTaskIdentifier.invalid // main thread only
    private var ended = false

    init() {
        DispatchQueue.main.async { [self] in
            guard !ended else { return }
            id = UIApplication.shared.beginBackgroundTask(withName: "download ranges") { [self] in
                onExpiry?()
                finish()
            }
        }
    }

    func end() { DispatchQueue.main.async { self.finish() } }

    private func finish() {
        ended = true
        if id != .invalid { UIApplication.shared.endBackgroundTask(id) }
        id = .invalid
    }
}
