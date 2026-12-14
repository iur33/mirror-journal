import Darwin
import Foundation

// One JSON object over standard input, never a command-line argument.
// Avoid echoing to the terminal and reject inactive/abandoned prompts after 90s.
func readStdinNote(zone: TimeZone) throws -> Note {
  let fd = STDIN_FILENO
  let tty = isatty(fd) == 1
  var previous = termios()
  if tty {
    guard tcgetattr(fd, &previous) == 0 else { throw Stop("TTY_UNAVAILABLE") }
    var quiet = previous
    quiet.c_lflag &= ~tcflag_t(ECHO | ECHONL)
    guard tcsetattr(fd, TCSANOW, &quiet) == 0 else { throw Stop("TTY_UNAVAILABLE") }
  }
  defer { if tty { _ = tcsetattr(fd, TCSANOW, &previous) } }
  print("READY_FOR_JSON")
  fflush(stdout)
  var data = Data()
  let deadline = ProcessInfo.processInfo.systemUptime + 90
  while data.count <= 3072 {
    let remaining = deadline - ProcessInfo.processInfo.systemUptime
    var p = pollfd(fd: fd, events: Int16(POLLIN), revents: 0)
    guard remaining > 0, poll(&p, 1, Int32(remaining * 1000)) > 0 else {
      throw Stop("STDIN_TIMEOUT")
    }
    var buf = [UInt8](repeating: 0, count: 3073)
    let n = read(fd, &buf, buf.count)
    guard n >= 0 else { throw Stop("STDIN_ERROR") }
    if n == 0 { break }
    data.append(contentsOf: buf.prefix(n))
    if data.contains(10) { break }
  }
  return try Note(data, zone: zone)
}
