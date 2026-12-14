import Darwin
import Foundation

@main struct Command {
  static func main() async {
    umask(0o077)
    var limits = rlimit(rlim_cur: 0, rlim_max: 0)
    _ = setrlimit(RLIMIT_CORE, &limits)
    do {
      guard CommandLine.arguments.count == 2 else { throw Stop("ONE_OPERATION_REQUIRED") }
      let op = CommandLine.arguments[1]
      #if ADMIN
        guard ["prepare", "check", "verify", "pause", "resume"].contains(op) else {
          throw Stop("UNKNOWN_OPERATION")
        }
        let target = try loadSettings()
        let fd = try takeLock()
        defer { close(fd) }
        let fm = FileManager.default
        switch op {
        case "prepare":
          if fm.fileExists(atPath: certURL.path) { try privateItem(certURL) }
          try prepare(target)
          print("PUBLIC_CERT_READY")
        case "check":
          let api = try await Google.connect(target)
          _ = try await api.fetch()
          print("DOCUMENT_CONFIRMED")
        case "verify":
          guard !fm.fileExists(atPath: paused.path) else { throw Stop("PAUSED") }
          if fm.fileExists(atPath: receipt.path) { try privateItem(receipt) }
          let api = try await Google.connect(target)
          let result = try await trial(api, receipt: receipt, zone: target.zone)
          try target.verification.write(to: ready, options: .atomic)
          print(result)
        case "pause":
          try Data().write(to: paused, options: .atomic)
          print("PAUSED")
        case "resume":
          if fm.fileExists(atPath: paused.path) { try fm.removeItem(at: paused) }
          print("PAUSE_CLEARED")
        default: throw Stop("UNKNOWN_OPERATION")
        }
      #else
        guard ["append", "self-check"].contains(op) else { throw Stop("UNKNOWN_OPERATION") }
        if op == "self-check" {
          let example = ["情境": "【直接观察】合成场景", "客观行为": "选了方案甲", "明确理由": "未说明", "必要背景": "无"]
          let note = try Note(JSONEncoder().encode(example), zone: TimeZone(secondsFromGMT: 0)!)
          guard note.entry.contains("来源：" + observationSource), note.duplicate(in: note.entry)
          else { throw Stop("PREFLIGHT_FAILED") }
          print("OFFLINE_OK " + observationSource)
          return
        }
        let target = try loadSettings()
        try checkReady(target)
        let note = try readStdinNote(zone: target.zone)
        let fd = try takeLock()
        defer { close(fd) }
        guard try loadSettings().verification == target.verification else {
          throw Stop("CONFIG_CHANGED")
        }
        try checkReady(target)
        let api = try await Google.connect(target)
        print(try await append(note, to: api))
      #endif
    } catch let error as Stop {
      print(error.message)
      exit(1)
    } catch {
      print("FAILED_NO_PRIVATE_DETAILS")
      exit(1)
    }
  }
}
