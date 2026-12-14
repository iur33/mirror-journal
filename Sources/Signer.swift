import Foundation
import Security

// File-based macOS login keychain, not the synchronizable data-protection keychain.
func loginKeychain() throws -> SecKeychain {
  var ref: SecKeychain?
  let path = NSHomeDirectory() + "/Library/Keychains/login.keychain-db"
  guard SecKeychainOpen(path, &ref) == errSecSuccess, let chain = ref else {
    throw Stop("LOGIN_KEYCHAIN_UNAVAILABLE")
  }
  return chain
}

func signingKey(_ target: Settings, create: Bool = false) throws -> SecKey {
  let keyTag = Data(("mirror-journal." + target.binding).utf8)
  let chain = try loginKeychain()
  let q: [CFString: Any] = [
    kSecClass: kSecClassKey, kSecAttrKeyType: kSecAttrKeyTypeRSA,
    kSecAttrKeyClass: kSecAttrKeyClassPrivate, kSecAttrApplicationTag: keyTag,
    kSecMatchSearchList: [chain], kSecReturnRef: true, kSecMatchLimit: kSecMatchLimitOne,
  ]
  var found: CFTypeRef?
  let status = SecItemCopyMatching(q as CFDictionary, &found)
  let key: SecKey
  if status == errSecSuccess, let item = found {
    key = item as! SecKey
  } else if status == errSecItemNotFound && create {
    guard !FileManager.default.fileExists(atPath: certURL.path) else {
      throw Stop("KEY_MISSING_CERT_EXISTS")
    }
    #if ADMIN
      let code = createBoundSigner(chain, keyTag as CFData)
      guard code == errSecSuccess else { throw Stop("KEY_CREATION_FAILED_" + String(code)) }
      return try signingKey(target)
    #else
      throw Stop("KEY_NOT_AVAILABLE")
    #endif
  } else {
    throw Stop("KEY_NOT_AVAILABLE")
  }
  guard SecKeyGetBlockSize(key) == 256,
    SecKeyIsAlgorithmSupported(key, .sign, .rsaSignatureMessagePKCS1v15SHA256)
  else { throw Stop("UNSUPPORTED_KEY") }
  guard mirrorPolicy(key) == 6 else { throw Stop("KEY_POLICY_UNCONFIRMED") }
  return key
}

func sign(_ data: Data, with key: SecKey) throws -> Data {
  var error: Unmanaged<CFError>?
  guard
    let result = SecKeyCreateSignature(
      key, .rsaSignatureMessagePKCS1v15SHA256,
      data as CFData, &error)
  else { throw Stop("SIGN_FAILED") }
  return result as Data
}

#if ADMIN
  // X.509 v3: a neutral subject, 365-day validity and no identifying extensions.
  // Only the PUBLIC key ever has an external representation.
  private func der(_ tag: UInt8, _ bytes: Data) -> Data {
    let n = bytes.count
    let length: [UInt8] =
      n < 128 ? [UInt8(n)] : n < 256 ? [0x81, UInt8(n)] : [0x82, UInt8(n >> 8), UInt8(n & 255)]
    return Data([tag] + length) + bytes
  }
  private func sequence(_ parts: Data...) -> Data { der(0x30, parts.reduce(Data(), +)) }
  private func bitString(_ x: Data) -> Data { der(3, Data([0]) + x) }
  private func utc(_ d: Date) -> Data {
    let f = DateFormatter()
    f.locale = Locale(identifier: "en_US_POSIX")
    f.timeZone = TimeZone(secondsFromGMT: 0)
    f.dateFormat = "yyMMddHHmmss'Z'"
    return der(23, Data(f.string(from: d).utf8))
  }

  func certificate(_ key: SecKey) throws -> Data {
    guard let publicKey = SecKeyCopyPublicKey(key),
      let raw = SecKeyCopyExternalRepresentation(publicKey, nil)
    else { throw Stop("NO_PUBLIC_KEY") }
    let oid = Data([0x2a, 0x86, 0x48, 0x86, 0xf7, 0x0d, 1, 1])
    let sigAlg = sequence(der(6, oid + Data([11])), Data([5, 0]))
    let rsa = sequence(der(6, oid + Data([1])), Data([5, 0]))
    let cn = sequence(der(6, Data([0x55, 4, 3])), der(12, Data("Local Signing Key".utf8)))
    let name = sequence(der(0x31, cn))
    var serial = Data(count: 16)
    guard
      serial.withUnsafeMutableBytes({ SecRandomCopyBytes(kSecRandomDefault, 16, $0.baseAddress!) })
        == 0
    else { throw Stop("NO_RANDOM") }
    serial[0] = (serial[0] & 0x7f) | 1
    let validity = sequence(
      utc(Date().addingTimeInterval(-600)), utc(Date().addingTimeInterval(365 * 86400)))
    let tbs = sequence(
      der(0xa0, Data([2, 1, 2])), der(2, serial), sigAlg, name, validity, name,
      sequence(rsa, bitString(raw as Data)))
    let signature = try sign(tbs, with: key)
    let encoded = sequence(tbs, sigAlg, bitString(signature))
    guard SecCertificateCreateWithData(nil, encoded as CFData) != nil,
      SecKeyVerifySignature(
        publicKey, .rsaSignatureMessagePKCS1v15SHA256,
        tbs as CFData, signature as CFData, nil)
    else { throw Stop("CERT_FAILED") }
    let body = encoded.base64EncodedString(options: [.lineLength64Characters, .endLineWithLineFeed])
    return Data(("-----BEGIN CERTIFICATE-----\n" + body + "\n-----END CERTIFICATE-----\n").utf8)
  }

  func prepare(_ target: Settings) throws {
    let key = try signingKey(target, create: true)
    if !FileManager.default.fileExists(atPath: certURL.path) {
      try certificate(key).write(to: certURL, options: .withoutOverwriting)
    }
    let bytes = try Data(contentsOf: certURL)
    let clean = String(decoding: bytes, as: UTF8.self).split(separator: "\n").filter {
      !$0.hasPrefix("-")
    }.joined()
    guard let derData = Data(base64Encoded: clean),
      let cert = SecCertificateCreateWithData(nil, derData as CFData),
      let pub = SecCertificateCopyKey(cert)
    else { throw Stop("CERT_UNREADABLE") }
    let challenge = Data(UUID().uuidString.utf8)
    guard
      SecKeyVerifySignature(
        pub, .rsaSignatureMessagePKCS1v15SHA256, challenge as CFData,
        try sign(challenge, with: key) as CFData, nil)
    else { throw Stop("KEY_MISMATCH") }
  }

#endif
