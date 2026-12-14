import Darwin
import Foundation

let base = FileManager.default.homeDirectoryForCurrentUser
  .appendingPathComponent("Library/Application Support/Mirror Journal")
let configURL = base.appendingPathComponent("config.json")
let certURL = base.appendingPathComponent("public.pem")
let state = base.appendingPathComponent("state")
let receipt = state.appendingPathComponent("pending-probe.json")
let ready = state.appendingPathComponent("verified")
let paused = state.appendingPathComponent("paused")

func privateItem(_ url: URL, folder: Bool = false) throws {
  let fm = FileManager.default
  let a = try fm.attributesOfItem(atPath: url.path)
  guard url.resolvingSymlinksInPath().path == url.path,
    !fm.isUbiquitousItem(at: url),
    a[.type] as? FileAttributeType == (folder ? .typeDirectory : .typeRegular),
    (a[.ownerAccountID] as? NSNumber)?.uint32Value == getuid(),
    (a[.posixPermissions] as? NSNumber)?.intValue == (folder ? 0o700 : 0o600),
    folder || (a[.referenceCount] as? NSNumber)?.intValue == 1
  else { throw Stop("STORAGE_NOT_PRIVATE") }
}

func loadSettings() throws -> Settings {
  try privateItem(base, folder: true)
  try privateItem(state, folder: true)
  try privateItem(configURL)
  return try Settings(data: Data(contentsOf: configURL))
}

func checkReady(_ target: Settings) throws {
  let fm = FileManager.default
  guard !fm.fileExists(atPath: paused.path),
    !fm.fileExists(atPath: receipt.path),
    fm.fileExists(atPath: ready.path)
  else { throw Stop("INACTIVE") }
  try privateItem(ready)
  guard try Data(contentsOf: ready) == target.verification else { throw Stop("REVERIFY_REQUIRED") }
}

func takeLock() throws -> Int32 {
  let fd = open(
    state.appendingPathComponent("writer.lock").path, O_CREAT | O_RDWR | O_NOFOLLOW, 0o600)
  guard fd >= 0 else { throw Stop("LOCK_UNAVAILABLE") }
  if flock(fd, LOCK_EX | LOCK_NB) != 0 {
    close(fd)
    throw Stop("BUSY")
  }
  return fd
}
