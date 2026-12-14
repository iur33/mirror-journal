import CryptoKit
import Foundation

private func digest(_ s: String) -> String {
  SHA256.hash(data: Data(s.utf8)).map { String(format: "%02x", $0) }.joined()
}
private struct Trial: Codable {
  let marker: UUID
  let day: String
  let tab: String
  let start: Int
  let prefix: String
  let blank: Bool
  var suffix: String {
    (blank ? "" : "\n\n") + "【Mirror Journal 模拟测试记录 · " + marker.uuidString + "】\n日期：" + day
      + "\n来源：Setup\n情境：本机追加验证\n客观行为：合成测试，无真实用户行为\n明确理由：验证连接\n必要背景：测试后移除此条"
  }
}

// This is the only removal path. No caller can supply a deletion range or existing diary content.
func trial(_ diary: Diary, receipt: URL, zone: TimeZone) async throws -> String {
  let fm = FileManager.default
  let before = try await diary.fetch()
  let ticket: Trial
  if fm.fileExists(atPath: receipt.path) {
    ticket = try JSONDecoder().decode(Trial.self, from: Data(contentsOf: receipt))
    if ticket.tab == before.tab, before.end == ticket.start, digest(before.text) == ticket.prefix {
      try fm.removeItem(at: receipt)
      throw Stop("TEST_NOT_PRESENT_RECHECK_BEFORE_RETRY")
    }
  } else {
    ticket = Trial(
      marker: UUID(), day: journalDay(zone), tab: before.tab, start: before.end,
      prefix: digest(before.text), blank: before.text.isEmpty)
    try JSONEncoder().encode(ticket).write(to: receipt, options: .withoutOverwriting)
    do { try await diary.change(before.insert(ticket.suffix), revision: before.rev) } catch
    { /* Always read back, including a lost response. */  }
  }
  let after = try await diary.fetch()
  let suffix = ticket.suffix
  guard after.tab == ticket.tab, after.end == ticket.start + suffix.utf16.count,
    after.text.hasSuffix(suffix),
    digest(String(after.text.dropLast(suffix.count))) == ticket.prefix,
    after.text.components(separatedBy: ticket.marker.uuidString).count == 2
  else { throw Stop("TEST_MISMATCH_NO_DELETION") }
  var span: Object = ["startIndex": ticket.start, "endIndex": after.end]
  if !ticket.tab.isEmpty { span["tabId"] = ticket.tab }
  do { try await diary.change(["deleteContentRange": ["range": span]], revision: after.rev) } catch
  { /* No retries if cleanup conflicts. */  }
  let restored = try await diary.fetch()
  guard restored.tab == ticket.tab, restored.end == ticket.start,
    digest(restored.text) == ticket.prefix
  else { throw Stop("TEST_CLEANUP_UNCONFIRMED") }
  try fm.removeItem(at: receipt)
  return "TEST_APPENDED_VERIFIED_REMOVED"
}
