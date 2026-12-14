import CryptoKit
import Foundation

struct Settings {
  let documentID: String
  let documentTitle: String
  let serviceAccount: String
  let zone: TimeZone

  init(data: Data) throws {
    let keys = Set(["documentID", "documentTitle", "serviceAccount", "timeZone"])
    guard data.count < 8192,
      let fields = try? JSONDecoder().decode([String: String].self, from: data),
      Set(fields.keys) == keys,
      let id = fields["documentID"],
      id.range(of: #"\A[a-zA-Z0-9_-]{16,150}\z"#, options: .regularExpression) != nil,
      let title = fields["documentTitle"],
      !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
      title.rangeOfCharacter(from: .newlines) == nil,
      let service = fields["serviceAccount"],
      service.range(
        of:
          #"\A[a-z][a-z0-9-]{4,28}[a-z0-9]@[a-z][a-z0-9-]{4,28}[a-z0-9]\.iam\.gserviceaccount\.com\z"#,
        options: .regularExpression) != nil,
      let timeZone = fields["timeZone"], let tz = TimeZone(identifier: timeZone)
    else { throw Stop("INVALID_CONFIG") }
    documentID = id
    documentTitle = title
    serviceAccount = service
    zone = tz
  }

  // Neither key namespace nor activation marker is shared with another target.
  var binding: String { digest(documentID + "\n" + serviceAccount) }
  var verification: Data {
    Data(digest(binding + "\n" + documentTitle + "\n" + zone.identifier).utf8)
  }

  private func digest(_ value: String) -> String {
    SHA256.hash(data: Data(value.utf8)).map { String(format: "%02x", $0) }.joined()
  }
}
