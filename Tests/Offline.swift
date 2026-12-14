import Foundation

let targetID = "synthetic_document_01"
let title = "示例日记"
let zone = TimeZone(identifier: "Asia/Shanghai")!
let exampleAccount = ["sample-writer", "example-project.iam.gserviceaccount.com"].joined(
  separator: "@")
let settings = try! Settings(
  data: JSONEncoder().encode([
    "documentID": targetID, "documentTitle": title, "serviceAccount": exampleAccount,
    "timeZone": "Asia/Shanghai",
  ]))

final class Dummy: Diary {
  var text = "已有内容☀️\n🌿，勿覆盖"
  var edits = 0
  var concurrent = false
  var loseReply = false
  var wrong = false
  var badTitle = false
  func fetch() async throws -> Snapshot {
    let element: Object = ["textRun": ["content": text + "\n"]]
    let paragraph: Object = ["elements": [element]]
    let part: Object = ["endIndex": text.utf16.count + 2, "paragraph": paragraph]
    let tab: Object = ["tabId": "t.0", "documentTab": ["body": ["content": [part]]]]
    return try Snapshot(
      [
        "documentId": wrong ? "not-the-document" : targetID,
        "title": badTitle ? "other" : title, "revisionId": "r\(edits)", "tabs": [tab],
      ], target: settings)
  }
  func change(_ req: Object, revision: String) async throws {
    guard revision == "r\(edits)" else { throw Stop("conflict") }
    if let r = req["insertText"] as? Object, let loc = r["location"] as? Object,
      loc["index"] as? Int == text.utf16.count + 1, let suffix = r["text"] as? String
    {
      text += suffix
      if concurrent { text += "其他作者的修改" }
    } else if let d = req["deleteContentRange"] as? Object, let span = d["range"] as? Object,
      let start = span["startIndex"] as? Int, span["endIndex"] as? Int == text.utf16.count + 1
    {
      text = String(decoding: text.utf16.prefix(start - 1), as: UTF16.self)
    } else {
      throw Stop("invalid request")
    }
    edits += 1
    if loseReply { throw Stop("lost") }
  }
}

func extraChecks() throws {
  let valid = ["情境": "【直接观察】整理清单", "客观行为": "希望先检查", "明确理由": "未说明", "必要背景": "无"]
  for tag in ["【本人自述】", "【直接观察】", "【意愿表达】"] {
    var sample = valid
    sample["情境"] = tag + "例子"
    _ = try Note(JSONEncoder().encode(sample), zone: zone)
  }
  for (k, v) in [
    ("来源", "覆盖来源"), ("情境", "没有标签"), ("情境", "【意愿表达】"), ("必要背景", ""),
    ("明确理由", String(repeating: "甲", count: 141)),
  ] {
    var sample = valid
    sample[k] = v
    let bytes = try JSONEncoder().encode(sample)
    precondition((try? Note(bytes, zone: zone)) == nil)
  }
  let before = ISO8601DateFormatter().date(from: "2025-01-01T15:59:59Z")!
  let bytes = try JSONEncoder().encode(valid)
  let first = try Note(bytes, zone: zone, now: before)
  let next = try Note(bytes, zone: zone, now: before.addingTimeInterval(1))
  precondition(!next.duplicate(in: first.entry))
  precondition(first.duplicate(in: first.entry.replacingOccurrences(of: "先检查", with: "先 检查")))
  precondition(!first.duplicate(in: first.entry.replacingOccurrences(of: "先检查", with: "先检查细节")))
  let conf = [
    "documentID": targetID, "documentTitle": title, "serviceAccount": exampleAccount,
    "timeZone": "Asia/Shanghai",
  ]
  for (k, v) in [
    ("documentID", "../bad"), ("timeZone", "invalid"), ("serviceAccount", "bad"),
    ("documentTitle", ""), ("extra", "x"),
  ] {
    var changed = conf
    changed[k] = v
    let data = try JSONEncoder().encode(changed)
    precondition((try? Settings(data: data)) == nil)
  }
  var newer = conf
  newer["documentID"] = "another_synthetic_doc"
  let other = try Settings(data: JSONEncoder().encode(newer))
  precondition(settings.verification != other.verification && settings.binding != other.binding)
}

@main struct Tests {
  static func main() async throws {
    if CommandLine.arguments.contains("--demo") {
      let bytes = try Data(contentsOf: URL(fileURLWithPath: "examples/observation.json"))
      let note = try Note(bytes, zone: zone)
      let diary = Dummy()
      diary.text = ""
      print("离线演示 · 仅在内存中生成示例")
      print(try await append(note, to: diary))
      print(diary.text)
      print("再次提交同一示例", try await append(note, to: diary))
      return
    }
    try extraChecks()
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: false)
    defer { try? FileManager.default.removeItem(at: dir) }
    let deco: Object = ["horizontalRule": [:]]
    let lastRun: Object = ["textRun": ["content": "\n"]]
    let para: Object = ["elements": [deco, lastRun]]
    let exampleTab: Object = [
      "documentTab": ["body": ["content": [["table": [:]], ["paragraph": para, "endIndex": 10]]]]
    ]
    let mixed = try Snapshot(
      ["documentId": targetID, "title": title, "revisionId": "mixed", "tabs": [exampleTab]],
      target: settings)
    precondition(mixed.end == 9 && mixed.text.contains("\u{fffc}"))
    let receipt = dir.appendingPathComponent("receipt")
    let d = Dummy()
    let initial = d.text
    _ = try await trial(d, receipt: receipt, zone: zone)
    precondition(
      d.edits == 2 && d.text == initial && !FileManager.default.fileExists(atPath: receipt.path))
    d.text = ""
    _ = try await trial(d, receipt: receipt, zone: zone)
    precondition(d.text.isEmpty)
    let fixture = ["情境": "【直接观察】合成场景", "客观行为": "选择先核实", "明确理由": "未说明", "必要背景": "无"]
    let n = try Note(JSONEncoder().encode(fixture), zone: zone)
    #if ANTIGRAVITY
      let expectedSource = "Antigravity Mac"
      let otherSource = "Codex Mac"
    #else
      let expectedSource = "Codex Mac"
      let otherSource = "Antigravity Mac"
    #endif
    precondition(n.entry.contains("来源：" + expectedSource + "\n"))
    let otherChannel = Dummy()
    otherChannel.text = n.entry.replacingOccurrences(of: expectedSource, with: otherSource)
    let otherCode = try await append(n, to: otherChannel)
    precondition(otherCode == "DUPLICATE_SKIPPED" && otherChannel.edits == 0)
    let distinct = try Note(
      JSONEncoder().encode(["情境": "【意愿表达】后续安排", "客观行为": "调整计划", "明确理由": "未说明", "必要背景": "无"]),
      zone: zone)
    let added = try await append(distinct, to: otherChannel)
    precondition(added == "APPENDED" && otherChannel.edits == 1)
    precondition(otherChannel.text.contains("来源：" + expectedSource))
    precondition(otherChannel.text.contains("来源：" + otherSource))
    let ok = try await append(n, to: d)
    let repeatCode = try await append(n, to: d)
    precondition(ok == "APPENDED" && repeatCode == "DUPLICATE_SKIPPED" && d.edits == 5)
    for invalid in [
      "a@example.invalid", "上下文\n日期：今天", "含密钥", "MBTI", "https://example.invalid", "123456789",
    ] {
      var bad = fixture
      bad["必要背景"] = invalid
      let data = try JSONEncoder().encode(bad)
      precondition((try? Note(data, zone: zone)) == nil)
    }
    d.wrong = true
    let mismatch = try? await d.fetch()
    precondition(mismatch == nil)
    d.wrong = false
    d.badTitle = true
    let mismatch2 = try? await d.fetch()
    precondition(mismatch2 == nil)
    let concurrent = Dummy()
    concurrent.concurrent = true
    do {
      _ = try await append(n, to: concurrent)
      preconditionFailure("A concurrent change must not be reported as confirmed")
    } catch let e as Stop {
      precondition(e.message == "UNCONFIRMED_NO_RETRY" && concurrent.edits == 1)
    }
    let lost = Dummy()
    lost.loseReply = true
    let status = try await append(n, to: lost)
    precondition(status == "PRESENT_AFTER_RECHECK" && lost.edits == 1)
    let interrupted = Dummy()
    interrupted.loseReply = true
    _ = try await trial(interrupted, receipt: receipt, zone: zone)
    precondition(interrupted.edits == 2 && interrupted.text == initial)
    let other = Dummy()
    other.concurrent = true
    let fail = try? await trial(other, receipt: receipt, zone: zone)
    precondition(fail == nil && other.edits == 1 && other.text.hasSuffix("其他作者的修改"))
    let refusedAgain = try? await trial(other, receipt: receipt, zone: zone)
    precondition(refusedAgain == nil && other.edits == 1)
    precondition(FileManager.default.fileExists(atPath: receipt.path))
    print(
      "PASS: \(expectedSource) cross-source dedup + distinct event, empty + existing Unicode, exact cleanup, dedup, 6 filters, ID/title, lost response, concurrent edit"
    )
  }
}
