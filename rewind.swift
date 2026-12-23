import AppKit
import Foundation

struct Session {
    let consent: Bool
    let allowed: Set<String>
    let denied: Set<String>
    var previous: String? = nil

    mutating func sample(_ current: () -> String?, at date: Date) -> String? {
        guard consent else { return nil }
        guard let id = current(), allowed.contains(id), !denied.contains(id),
              id.range(of: "^[A-Za-z0-9._-]+$", options: .regularExpression) != nil
        else { previous = nil; return nil }
        guard previous != id else { return nil }
        previous = id
        return ISO8601DateFormatter().string(from: date) + "\t" + id + "\n"
    }
}

func check() {
    var blocked = Session(consent: false, allowed: ["demo"], denied: [])
    let now = Date(timeIntervalSince1970: 0)
    precondition(blocked.sample({ fatalError("unexpected read") }, at: now) == nil)
    var s = Session(consent: true, allowed: ["demo","private"], denied: ["private"])
    precondition(s.sample({"private"}, at: now) == nil)
    precondition(s.sample({"other"}, at: now) == nil)
    precondition(s.sample({"demo"}, at: now) == "1970-01-01T00:00:00Z\tdemo\n")
    precondition(s.sample({"demo"}, at: now) == nil)
    precondition(s.sample({nil}, at: now) == nil)
    precondition(s.sample({"demo"}, at: now) != nil)
    print("7 privacy and transition checks passed")
}

func run() throws {
    let args = Array(CommandLine.arguments.dropFirst())
    if args == ["--test"] { check(); return }
    guard args.count == 3, args[0] == "record", isatty(STDIN_FILENO) == 1 else {
        print("Usage: swift rewind.swift record allowed.bundle,another.bundle denied.bundle")
        return
    }
    let allowed = Set(args[1].split(separator: ",").map(String.init))
    let denied = Set(args[2].split(separator: ",").map(String.init))
        .union(["com.apple.keychainaccess","com.apple.Passwords","com.apple.MobileSMS"])
    guard !allowed.subtracting(denied).isEmpty else { print("Empty allowlist"); return }
    let url = URL(fileURLWithPath: "rewind-\(UUID().uuidString).tsv")
    print("Записывать время UTC и bundle ID при переходе в приложения из списка")
    print(allowed.subtracting(denied).sorted())
    print("Файл без шифрования", url.path)
    print("Опрос каждые 2 секунды до Ctrl+C. Для согласия введите START")
    guard readLine() == "START" else { print("Отменено"); return }
    let fd = open(url.path, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW, 0o600)
    guard fd >= 0 else { print("Cannot create log"); exit(1) }
    let file = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
    var session = Session(consent: true, allowed: allowed, denied: denied)
    print("Идёт запись. Ctrl+C для остановки.")
    while true {
        let line = session.sample({ NSWorkspace.shared.frontmostApplication?.bundleIdentifier }, at: Date())
        if let line = line { try file.write(contentsOf: Data(line.utf8)) }
        RunLoop.current.run(until: Date().addingTimeInterval(2))
    }
}
try run()
