import Foundation

/// Where a reply goes: the notification on the phone and the chat it showed at the time.
struct ReplyTarget: Equatable {
    let key: String
    let chat: String
}

enum ReplyFailure: Equatable {
    case notConnected, gone, chatChanged, locked, noAnswer, refused

    var explanation: String {
        switch self {
        case .notConnected: return "AirDoxx isn't connected to the phone."
        case .gone: return "That notification is no longer on the phone."
        case .chatChanged: return "That notification now shows a different chat."
        case .locked: return "Unlock the phone first. This app doesn't allow replies while it's locked."
        case .noAnswer: return "The phone didn't answer, so it may or may not have been sent. Check the chat first."
        case .refused: return "The app on the phone didn't accept it."
        }
    }
}

/// A line from the phone helper. The format is described in PhoneHelper/ReplyHelper.java.
enum ReplyMessage: Equatable {
    case ready
    case canReply(key: String, when: String, chat: String)
    case gone(key: String)
    case sent(id: Int)
    case failed(id: Int, ReplyFailure)
    case unavailable(String)

    init?(line: String) {
        let p = line.trimmed.split(separator: " ").map(String.init)
        guard p.count >= 2, p[0] == "AD1" else { return nil }
        switch (p[1], p.count) {
        case ("READY", 2): self = .ready
        case ("CAN", 5):
            guard let key = Self.decode(p[2]), let chat = Self.decode(p[4]) else { return nil }
            self = .canReply(key: key, when: p[3], chat: chat)
        case ("GONE", 3):
            guard let key = Self.decode(p[2]) else { return nil }
            self = .gone(key: key)
        case ("OK", 3):
            guard let id = Int(p[2]) else { return nil }
            self = .sent(id: id)
        case ("ERR", 4):
            guard let id = Int(p[2]) else { return nil }
            let reasons: [String: ReplyFailure] = ["GONE": .gone, "CHANGED": .chatChanged, "LOCKED": .locked]
            self = .failed(id: id, reasons[p[3]] ?? .refused)
        case ("UNAVAILABLE", 3): self = .unavailable(p[2])
        default: return nil
        }
    }

    static func command(id: Int, target: ReplyTarget, text: String) -> String {
        "REPLY \(id) \(encode(target.key)) \(encode(target.chat)) \(encode(text))\n"
    }

    private static func encode(_ s: String) -> String { s.isEmpty ? "-" : Data(s.utf8).base64EncodedString() }

    private static func decode(_ s: String) -> String? {
        if s == "-" { return "" }
        return Data(base64Encoded: s).map { String(decoding: $0, as: UTF8.self) }
    }
}

/// The phone notifications that can be answered right now.
struct ReplyBook {
    private var entries: [String: (when: String, chat: String)] = [:]

    mutating func add(key: String, when: String, chat: String) { entries[key] = (when, chat) }
    mutating func remove(key: String) { entries[key] = nil }

    /// Matches a notification read from `dumpsys`. The time has to match too, so a reply can't be
    /// tied to a newer notification than the one shown on the Mac.
    func target(key: String, when: String) -> ReplyTarget? {
        let when = String(when.prefix { $0 != "/" })   // dumpsys prints "when=<ms>/<ms>"
        if let e = entries[key] { return e.when == when ? ReplyTarget(key: key, chat: e.chat) : nil }
        // Tags with a line break: the bridge only knows "pkg|id|start of tag". Real keys are "user|pkg|id|tag|uid".
        let matches = entries.filter { full, e in
            guard e.when == when, let bar = full.firstIndex(of: "|") else { return false }
            return full[full.index(after: bar)...].hasPrefix(key)
        }
        guard matches.count == 1, let match = matches.first else { return nil }
        return ReplyTarget(key: match.key, chat: match.value.chat)
    }
}

/// Runs the reply helper on the phone and sends replies through it. The helper is started over adb
/// like the scrcpy server: nothing is installed, and it removes itself when its input closes.
/// If it can't run, notifications simply have no Reply button.
final class PhoneReplies {
    private let queue = DispatchQueue(label: "airdoxx.replies")
    private var process: Process?
    private var input: FileHandle?
    private var buffer = Data()
    private var book = ReplyBook()
    private var waiting: [Int: (ReplyFailure?) -> Void] = [:]
    private var nextID = 1
    private var run = 0   // ignores events from an earlier helper

    func start(serial: String) {
        queue.async { self.stopNow(); self.launch(serial: serial) }
    }

    func stop() { queue.async { self.stopNow() } }

    func target(key: String, when: String) -> ReplyTarget? {
        queue.sync { input == nil ? nil : book.target(key: key, when: when) }
    }

    /// `completion` runs on the main thread; nil means the phone accepted the reply.
    func send(_ text: String, to target: ReplyTarget, completion: @escaping (ReplyFailure?) -> Void) {
        let done: (ReplyFailure?) -> Void = { failure in DispatchQueue.main.async { completion(failure) } }
        queue.async {
            guard let input = self.input else { return done(.notConnected) }
            let id = self.nextID
            self.nextID += 1
            self.waiting[id] = done
            do {
                try input.write(contentsOf: Data(ReplyMessage.command(id: id, target: target, text: text).utf8))
            } catch {
                self.waiting[id] = nil
                return done(.notConnected)
            }
            self.queue.asyncAfter(deadline: .now() + 10) { self.waiting.removeValue(forKey: id)?(.noAnswer) }
        }
    }

    // MARK: On `queue`

    private func stopNow() {
        run += 1
        try? input?.close()   // the helper ends when its input closes
        input = nil
        process = nil
        buffer = Data()
        book = ReplyBook()
        let pending = waiting.values
        waiting = [:]
        pending.forEach { $0(.noAnswer) }
    }

    private func launch(serial: String) {
        guard let adb = ADB.shared.path,
              let jar = Bundle.main.url(forResource: "reply-helper", withExtension: "jar") else {
            NotificationBridge.log("replies off: no helper in this build")
            return
        }
        // A new name each time, so an ending helper can't delete the next one's file.
        let remote = "/data/local/tmp/airdoxx-replies-\(UUID().uuidString.prefix(8)).jar"
        guard (try? ADB.shared.run(["push", jar.path, remote], serial: serial, timeout: 15)) != nil else {
            NotificationBridge.log("replies off: could not copy the helper")
            return
        }
        let p = Process()
        p.executableURL = URL(fileURLWithPath: adb)
        p.arguments = ["-s", serial, "shell", "CLASSPATH=\(remote) app_process / airdoxx.ReplyHelper; rm -f \(remote)"]
        let stdin = Pipe(), stdout = Pipe()
        p.standardInput = stdin
        p.standardOutput = stdout
        p.standardError = FileHandle.nullDevice
        _ = fcntl(stdin.fileHandleForWriting.fileDescriptor, F_SETNOSIGPIPE, 1)
        let current = run
        stdout.fileHandleForReading.readabilityHandler = { [weak self] handle in
            let data = handle.availableData
            if data.isEmpty { handle.readabilityHandler = nil }
            self?.queue.async { self?.received(data, run: current) }
        }
        do { try p.run() } catch {
            stdout.fileHandleForReading.readabilityHandler = nil
            NotificationBridge.log("replies off: could not start the helper")
            return
        }
        process = p
        input = stdin.fileHandleForWriting
    }

    private func received(_ data: Data, run: Int) {
        guard run == self.run else { return }
        if data.isEmpty {
            NotificationBridge.log("replies off: the helper ended")
            return stopNow()
        }
        buffer.append(data)
        while let end = buffer.firstIndex(of: UInt8(ascii: "\n")) {
            let line = String(decoding: buffer[buffer.startIndex..<end], as: UTF8.self)
            buffer.removeSubrange(buffer.startIndex...end)
            if let message = ReplyMessage(line: line) { handle(message) }
        }
    }

    private func handle(_ message: ReplyMessage) {
        switch message {
        case .ready: NotificationBridge.log("replies on")
        case let .canReply(key, when, chat): book.add(key: key, when: when, chat: chat)
        case let .gone(key): book.remove(key: key)
        case let .sent(id): waiting.removeValue(forKey: id)?(nil)
        case let .failed(id, failure): waiting.removeValue(forKey: id)?(failure)
        case let .unavailable(reason): NotificationBridge.log("replies off: \(reason)")
        }
    }
}
