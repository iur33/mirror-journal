import Foundation

typealias Object = [String: Any]
struct Stop: Error {
  let message: String
  init(_ message: String) { self.message = message }
}

func journalDay(_ zone: TimeZone, now: Date = Date()) -> String {
  let formatter = DateFormatter()
  formatter.locale = Locale(identifier: "en_US_POSIX")
  formatter.timeZone = zone
  formatter.dateFormat = "yyyy-MM-dd"
  return formatter.string(from: now)
}

protocol Diary {
  func fetch() async throws -> Snapshot
  func change(_ request: Object, revision: String) async throws
}

struct Snapshot {
  let rev: String
  let tab: String
  let end: Int
  let text: String
  init(_ obj: Object, target: Settings) throws {
    guard obj["documentId"] as? String == target.documentID,
      obj["title"] as? String == target.documentTitle
    else {
      throw Stop("DOCUMENT_MISMATCH")
    }
    guard let revision = obj["revisionId"] as? String, !revision.isEmpty else {
      throw Stop("NO_EDIT_REVISION")
    }
    guard let tabs = obj["tabs"] as? [Object], !tabs.isEmpty else { throw Stop("NO_DOCUMENT_TABS") }
    guard tabs.count == 1, (tabs[0]["childTabs"] as? [Object] ?? []).isEmpty else {
      throw Stop("MULTIPLE_TABS_REQUIRE_SELECTION")
    }
    let id = tabs[0]["tabId"] as? String ?? ""
    guard let document = tabs[0]["documentTab"] as? Object,
      let body = document["body"] as? Object, let parts = body["content"] as? [Object],
      let last = parts.last, last["paragraph"] != nil,
      let final = last["endIndex"] as? Int, final > 1
    else { throw Stop("NO_WRITABLE_END") }
    // Never derive an edit index from flattened text. Retain opaque objects as
    // placeholders for comparison only. Existing content and styles are not rewritten.
    var t = ""
    for part in parts {
      if part["sectionBreak"] != nil { continue }
      guard let p = part["paragraph"] as? Object, let elements = p["elements"] as? [Object]
      else {
        t += "\u{fffc}\n"
        continue
      }
      for e in elements {
        if let run = e["textRun"] as? Object {
          t += run["content"] as? String ?? ""
        } else {
          t += "\u{fffc}"
        }
      }
    }
    guard t.hasSuffix("\n") else { throw Stop("NO_FINAL_PARAGRAPH") }
    rev = revision
    end = final - 1
    tab = id
    text = String(t.dropLast())
  }

  func insert(_ suffix: String) -> Object {
    var place: Object = ["index": end]
    if !tab.isEmpty { place["tabId"] = tab }
    return ["insertText": ["location": place, "text": suffix] as Object]
  }
}

private func normalize(_ s: String) -> String {
  s.precomposedStringWithCompatibilityMapping
    .components(separatedBy: .whitespacesAndNewlines).joined()
}

#if ANTIGRAVITY
  let observationSource = "Antigravity Mac"
#else
  let observationSource = "Codex Mac"
#endif

struct Note {
  let entry: String
  let behavior: String
  let date: String
  init(_ bytes: Data, zone: TimeZone, now: Date = Date()) throws {
    date = journalDay(zone, now: now)
    let fields = ["情境", "客观行为", "明确理由", "必要背景"]
    guard bytes.count <= 3072,
      let values = try? JSONDecoder().decode([String: String].self, from: bytes),
      Set(values.keys) == Set(fields)
    else { throw Stop("INVALID_FIELDS") }
    guard let context = values["情境"]?.trimmingCharacters(in: .whitespaces),
      ["【本人自述】", "【直接观察】", "【意愿表达】"].contains(where: {
        context.hasPrefix($0) && context.count > $0.count
      })
    else { throw Stop("MISSING_EVIDENCE_TAG") }
    var lines = ["日期：" + date, "来源：" + observationSource]
    for name in fields {
      let v = (values[name] ?? "").trimmingCharacters(in: .whitespaces)
      guard !v.isEmpty, v.count <= 140,
        !v.unicodeScalars.contains(where: {
          CharacterSet.controlCharacters.contains($0) || CharacterSet.newlines.contains($0)
            || $0.properties.generalCategory == .format
        })
      else { throw Stop("INVALID_LENGTH_OR_CONTROLS") }
      let blocked =
        #"(?i)(?:\b(?:bearer|password|secret|credential|token|api[_ -]?key)\b|PRIVATE KEY|sk-|密钥|密码|机密|保密|未公开|身份证|授权码|https?:|www\.|@|/Users/|/home/|[A-Z]:\\|[0-9]{7,}|[a-z0-9_=-]{24,}|[<>{}\x60]|MBTI|NASA\s*4D|人格评分|模拟测试记录)"#
      guard
        v.precomposedStringWithCompatibilityMapping.range(of: blocked, options: .regularExpression)
          == nil
      else { throw Stop("SENSITIVE_OR_UNSUPPORTED") }
      lines.append(name + "：" + v)
    }
    behavior = lines[3]
    entry = lines.joined(separator: "\n")
  }
  func duplicate(in text: String) -> Bool {
    var inDay = false
    for line in text.components(separatedBy: .newlines) {
      let value = normalize(line)
      if value.hasPrefix("日期:") { inDay = value == normalize("日期:" + date) }
      if inDay && value == normalize(behavior) { return true }
    }
    return false
  }
}

func append(_ note: Note, to diary: Diary) async throws -> String {
  let original = try await diary.fetch()
  if note.duplicate(in: original.text) { return "DUPLICATE_SKIPPED" }
  let suffix = (original.text.isEmpty ? "" : "\n\n") + note.entry
  do { try await diary.change(original.insert(suffix), revision: original.rev) } catch {
    // A timeout does not mean that a write failed. Never repeat it blindly.
    if let fresh = try? await diary.fetch(), note.duplicate(in: fresh.text) {
      return "PRESENT_AFTER_RECHECK"
    }
    throw Stop("UNCONFIRMED_NO_RETRY")
  }
  guard let fresh = try? await diary.fetch(), fresh.tab == original.tab,
    fresh.text == original.text + suffix
  else {
    throw Stop("UNCONFIRMED_NO_RETRY")
  }
  return "APPENDED"
}
