import Foundation
import Security

let tokenURL = "https://oauth2.googleapis.com/token"

private func url64(_ data: Data) -> String {
  data.base64EncodedString().replacingOccurrences(of: "+", with: "-")
    .replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "")
}
private func part(_ obj: Object) throws -> String {
  url64(try JSONSerialization.data(withJSONObject: obj))
}
private final class NoRedirect: NSObject, URLSessionTaskDelegate {
  func urlSession(
    _ session: URLSession, task: URLSessionTask,
    willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest,
    completionHandler: @escaping (URLRequest?) -> Void
  ) { completionHandler(nil) }
}

final class Google: Diary {
  private let session: URLSession
  private var token = ""
  private let target: Settings
  private let docsURL: String
  private init(target: Settings) {
    self.target = target
    self.docsURL = "https://docs.googleapis.com/v1/documents/" + target.documentID
    let c = URLSessionConfiguration.ephemeral
    c.urlCache = nil
    c.httpCookieStorage = nil
    c.urlCredentialStorage = nil
    c.requestCachePolicy = .reloadIgnoringLocalCacheData
    c.timeoutIntervalForRequest = 18
    c.timeoutIntervalForResource = 32
    session = URLSession(configuration: c, delegate: NoRedirect(), delegateQueue: nil)
  }
  deinit { session.invalidateAndCancel() }

  private func send(_ endpoint: String, body: Data? = nil) async throws -> Object {
    guard
      [tokenURL, docsURL + "?includeTabsContent=true", docsURL + ":batchUpdate"].contains(endpoint)
    else { throw Stop("TARGET_BLOCKED") }
    var r = URLRequest(url: URL(string: endpoint)!)
    if endpoint != tokenURL { r.setValue("Bearer " + token, forHTTPHeaderField: "Authorization") }
    if let post = body {
      r.httpMethod = "POST"
      r.httpBody = post
      r.setValue(
        endpoint == tokenURL ? "application/x-www-form-urlencoded" : "application/json",
        forHTTPHeaderField: "Content-Type")
    }
    let (data, response) = try await session.data(for: r)
    let status = (response as? HTTPURLResponse)?.statusCode ?? -1
    guard status == 200 else {
      throw Stop((endpoint == tokenURL ? "AUTH_" : "DOCS_") + String(status))
    }
    guard let obj = try JSONSerialization.jsonObject(with: data) as? Object else {
      throw Stop("REPLY_INVALID")
    }
    return obj
  }

  static func connect(_ target: Settings) async throws -> Google {
    let key = try signingKey(target)
    let now = Int(Date().timeIntervalSince1970)
    let head = try part(["alg": "RS256", "typ": "JWT"])
    let payload = try part([
      "iss": target.serviceAccount, "scope": "https://www.googleapis.com/auth/documents",
      "aud": tokenURL, "iat": now - 15, "exp": now + 300,
    ])
    let input = head + "." + payload
    let assertion = input + "." + url64(try sign(Data(input.utf8), with: key))
    let form =
      "grant_type=urn%3Aietf%3Aparams%3Aoauth%3Agrant-type%3Ajwt-bearer&assertion=" + assertion
    let client = Google(target: target)
    let reply = try await client.send(tokenURL, body: Data(form.utf8))
    guard let access = reply["access_token"] as? String, !access.isEmpty else {
      throw Stop("AUTH_FAILED")
    }
    client.token = access
    return client
  }
  func fetch() async throws -> Snapshot {
    try Snapshot(try await send(docsURL + "?includeTabsContent=true"), target: target)
  }
  func change(_ request: Object, revision: String) async throws {
    let update: Object = ["requests": [request], "writeControl": ["requiredRevisionId": revision]]
    _ = try await send(
      docsURL + ":batchUpdate", body: JSONSerialization.data(withJSONObject: update))
  }
}
