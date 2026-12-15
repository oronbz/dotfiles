import CoreGraphics
import Foundation
import ImageIO

func run(_ arguments: [String]) -> Data? {
  let process = Process()
  let output = Pipe()
  process.executableURL = URL(fileURLWithPath: "/usr/bin/env")
  process.arguments = arguments
  process.standardInput = FileHandle.nullDevice
  process.standardOutput = output
  process.standardError = FileHandle.nullDevice
  guard (try? process.run()) != nil else { return nil }
  let data = output.fileHandleForReading.readDataToEndOfFile()
  process.waitUntilExit()
  return process.terminationStatus == 0 ? data : nil
}

struct Simulator: Decodable {
  let udid: String
  let name: String
  let state: String
  var runtime: String?

  static func booted() -> [Simulator] {
    struct Listing: Decodable { let devices: [String: [Simulator]] }
    guard let data = run(["xcrun", "simctl", "list", "devices", "booted", "-j"]),
      let listing = try? JSONDecoder().decode(Listing.self, from: data)
    else { return [] }
    return listing.devices.sorted { $0.key > $1.key }.flatMap { runtime, simulators in
      let parts = runtime.split(separator: ".").last?.split(separator: "-") ?? []
      let label = "\(parts.first ?? "") \(parts.dropFirst().joined(separator: "."))"
      return simulators.filter { $0.state == "Booted" }.map {
        var simulator = $0
        simulator.runtime = label
        return simulator
      }
    }
  }

  /// Port of the Argent simulator-server attached to this simulator.
  var streamPort: UInt16? {
    guard let pids = run(["pgrep", "-f", "simulator-server ios --id \(udid)"]),
      let pid = String(decoding: pids, as: UTF8.self).split(separator: "\n").first,
      let listing = run(["lsof", "-nP", "-a", "-p", String(pid), "-iTCP", "-sTCP:LISTEN", "-Fn"])
    else { return nil }
    let address = String(decoding: listing, as: UTF8.self).split(separator: "\n").first { $0.hasPrefix("n") }
    return address?.split(separator: ":").last.flatMap { UInt16($0) }
  }

  func startStreamServer() {
    _ = run(["argent", "run", "screenshot", "--udid", udid, "--includeImageInContext", "false"])
  }

  func screenshot() -> Data? {
    let file = FileManager.default.temporaryDirectory.appendingPathComponent("simstream-\(getpid()).jpeg")
    defer { try? FileManager.default.removeItem(at: file) }
    guard run(["xcrun", "simctl", "io", udid, "screenshot", "--type=jpeg", file.path]) != nil else { return nil }
    return try? Data(contentsOf: file)
  }
}

struct Menu {
  private(set) var simulators: [Simulator] = []
  private(set) var selected = 0
  private(set) var current: String?
  private var hasMoved = false

  init(_ booted: [Simulator], current: String?) { update(booted, current: current) }

  mutating func move(by step: Int) {
    guard !simulators.isEmpty else { return }
    hasMoved = true
    selected = (selected + step + simulators.count) % simulators.count
  }

  /// Starts on the simulator after the current one, and keeps the user's choice once they move.
  mutating func update(_ booted: [Simulator], current: String?) {
    let chosen = simulators.indices.contains(selected) ? simulators[selected].udid : nil
    simulators = booted
    self.current = current
    if hasMoved {
      selected = booted.firstIndex { $0.udid == chosen } ?? max(0, min(selected, booted.count - 1))
    } else {
      let index = booted.firstIndex { $0.udid == current }
      selected = index.map { ($0 + 1) % booted.count } ?? 0
    }
  }
}

enum Content {
  case frame(Data)
  case message(String)
  case menu(Menu)
}

/// Hands the newest content to the render thread, dropping what it had no time to draw.
final class ContentSlot: @unchecked Sendable {
  private let condition = NSCondition()
  private var screen: Content?
  private var menu: Menu?
  private var isDirty = false

  func put(_ data: Data) { update(isVisible: menu == nil) { screen = .frame(data) } }
  func show(_ text: String) { update(isVisible: menu == nil) { screen = .message(text) } }
  func show(_ menu: Menu?) { update(isVisible: true) { self.menu = menu } }
  func invalidate() { update(isVisible: true) {} }

  private func update(isVisible: @autoclosure () -> Bool, _ change: () -> Void) {
    condition.withLock {
      change()
      guard isVisible() else { return }
      isDirty = true
      condition.signal()
    }
  }

  func next() -> Content? {
    condition.withLock {
      while !isDirty { condition.wait() }
      isDirty = false
      return menu.map(Content.menu) ?? screen
    }
  }
}

/// Feeds the slot with the screen of one booted simulator at a time.
final class Capture: @unchecked Sendable {
  private let wanted: String?
  private let slot: ContentSlot
  private let lock = NSLock()
  private let wake = DispatchSemaphore(value: 0)
  private var picked: String?
  private var mirrored: String?
  private var lastBooted: [Simulator] = []
  private var serverPort: UInt16?
  private var openSocket: Int32?

  init(wanted: String?, slot: ContentSlot) {
    self.wanted = wanted
    self.slot = slot
  }

  var current: String? { lock.withLock { mirrored } }
  var booted: [Simulator] { lock.withLock { lastBooted } }
  /// Port of the server being streamed from, nil while there is none to send touches to.
  var port: UInt16? { lock.withLock { serverPort } }

  func pick(_ simulator: Simulator) {
    lock.withLock {
      guard simulator.udid != mirrored else { return }
      picked = simulator.udid
      if let openSocket { shutdown(openSocket, SHUT_RDWR) }
      wake.signal()
    }
    slot.show(simulator.name)
  }

  func run() {
    var name = wanted ?? "simulator"
    var attempted: String?
    while true {
      let udid = takePick()
      let booted = Simulator.booted()
      lock.withLock { lastBooted = booted }
      let simulator = booted.first { $0.udid == udid }
        ?? booted.first { wanted == nil || $0.name == wanted || $0.udid == wanted }
      guard let simulator else {
        slot.show(booted.isEmpty ? "no booted simulator (q quits)" : "\(name) is not booted (s picks another, q quits)")
        attempted = nil
        _ = wake.wait(timeout: .now() + 2)
        continue
      }
      name = simulator.name
      lock.withLock { mirrored = simulator.udid }
      if simulator.streamPort == nil, attempted != simulator.udid {
        attempted = simulator.udid
        simulator.startStreamServer()
      }
      if let port = simulator.streamPort {
        lock.withLock { serverPort = port }
        stream(port: port)
        lock.withLock { serverPort = nil }
        attempted = nil
        _ = wake.wait(timeout: .now() + 0.5)
      } else if let data = simulator.screenshot() {
        slot.put(data)
      }
    }
  }

  private func takePick() -> String? {
    lock.withLock {
      while wake.wait(timeout: .now()) == .success {}
      if let picked { mirrored = picked }
      picked = nil
      return mirrored
    }
  }

  private func setOpenSocket(_ socket: Int32?) {
    lock.withLock {
      openSocket = socket
      if let socket, picked != nil { shutdown(socket, SHUT_RDWR) }
    }
  }

  /// Reads JPEGs from the server's MJPEG stream until it closes or the user switches simulator.
  private func stream(port: UInt16) {
    let socket = Darwin.socket(AF_INET, SOCK_STREAM, 0)
    guard socket >= 0 else { return }
    defer {
      setOpenSocket(nil)
      close(socket)
    }
    var address = sockaddr_in()
    address.sin_family = sa_family_t(AF_INET)
    address.sin_port = port.bigEndian
    address.sin_addr.s_addr = inet_addr("127.0.0.1")
    let connected = withUnsafePointer(to: &address) {
      $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
        connect(socket, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
      }
    }
    guard connected == 0 else { return }
    setOpenSocket(socket)
    // HTTP/1.0 keeps the server from splitting the body into chunks.
    let request = "GET /stream.mjpeg HTTP/1.0\r\nHost: localhost\r\n\r\n"
    guard send(socket, request, request.utf8.count, 0) > 0 else { return }

    let start = Data([0xFF, 0xD8, 0xFF])
    let end = Data([0xFF, 0xD9])
    var buffer = Data()
    var scanned = 0
    var chunk = [UInt8](repeating: 0, count: 1 << 18)
    while true {
      let count = recv(socket, &chunk, chunk.count, 0)
      guard count > 0 else { return }
      buffer.append(contentsOf: chunk[..<count])
      while let tail = buffer.range(of: end, in: scanned..<buffer.count) {
        if let head = buffer.range(of: start, in: 0..<tail.lowerBound) {
          slot.put(Data(buffer[head.lowerBound..<tail.upperBound]))
        }
        buffer = Data(buffer[tail.upperBound...])
        scanned = 0
      }
      scanned = max(0, buffer.count - 1)
    }
  }
}

final class Screen: @unchecked Sendable {
  private let acknowledged = DispatchSemaphore(value: 0)
  private var original = termios()
  private var sequence = 0
  private var shown: Int?
  private let lock = NSLock()
  private(set) var frames = 0
  private var phone: CGRect?
  private var menuRows: Range<Int>?

  func open() {
    tcgetattr(STDIN_FILENO, &original)
    var raw = original
    cfmakeraw(&raw)
    tcsetattr(STDIN_FILENO, TCSANOW, &raw)
    write("\u{1B}[?1049h\u{1B}[?25l\u{1B}[2J\u{1B}]2;simstream\u{07}\(mouseOn)")
  }

  func close() {
    lock.lock()
    write("\u{1B}[?1016l\u{1B}[?1006l\u{1B}[?1002l\u{1B}_Ga=d,d=A,q=2\u{1B}\\\u{1B}[?25h\u{1B}[?1049l")
    tcsetattr(STDIN_FILENO, TCSAFLUSH, &original)
  }

  // Drags in pixels where the terminal can, else in cells; the last request asks which.
  private let mouseOn = "\u{1B}[?1002h\u{1B}[?1006h\u{1B}[?1016h\u{1B}[?1016$p"

  /// A mouse position in cells, from the pixels or the 1-based cell the terminal reports.
  func cell(x: Int, y: Int, inPixels: Bool) -> CGPoint {
    var size = winsize()
    guard inPixels, ioctl(STDOUT_FILENO, TIOCGWINSZ, &size) == 0, size.ws_xpixel > 0, size.ws_ypixel > 0 else {
      return CGPoint(x: Double(x) - 0.5, y: Double(y) - 0.5)
    }
    return CGPoint(
      x: Double(x) * Double(size.ws_col) / Double(size.ws_xpixel),
      y: Double(y) * Double(size.ws_row) / Double(size.ws_ypixel))
  }

  /// Where a cell position falls on the mirrored screen, from 0 to 1 on each axis inside it.
  func phonePoint(_ cell: CGPoint) -> CGPoint? {
    lock.withLock {
      phone.map { CGPoint(x: (cell.x - $0.minX) / $0.width, y: (cell.y - $0.minY) / $0.height) }
    }
  }

  func menuIndex(_ cell: CGPoint) -> Int? {
    lock.withLock {
      guard let menuRows, menuRows.contains(Int(cell.y)) else { return nil }
      return Int(cell.y) - menuRows.lowerBound
    }
  }

  private var memoryName: String { "/simstream-\(getpid())-\(sequence)" }

  func releaseMemory() { shm_unlink(memoryName) }

  func acknowledge() { acknowledged.signal() }

  private func write(_ text: String) {
    var bytes = Array(text.utf8)[...]
    while !bytes.isEmpty {
      let count = bytes.withUnsafeBytes { Darwin.write(STDOUT_FILENO, $0.baseAddress, $0.count) }
      if count < 0, errno != EINTR, errno != EAGAIN { return }
      bytes = bytes.dropFirst(max(0, count))
    }
  }

  func show(message: String) {
    lock.lock()
    defer { lock.unlock() }
    shown = nil
    phone = nil
    menuRows = nil
    write("\u{1B}_Ga=d,d=A,q=2\u{1B}\\\u{1B}[2J\u{1B}[H\(message)")
  }

  func show(menu: Menu) {
    var size = winsize()
    guard ioctl(STDOUT_FILENO, TIOCGWINSZ, &size) == 0 else { return }
    let columns = Int(size.ws_col), rows = Int(size.ws_row)
    let runtimeWidth = menu.simulators.map { ($0.runtime ?? "").count }.max() ?? 0
    let longestName = menu.simulators.map(\.name.count).max() ?? 0
    let nameWidth = max(8, min(longestName, columns - runtimeWidth - 12))
    let hint = "↑↓ move   ⏎ mirror   esc back"
    let width = min(columns, max(hint.count, nameWidth + runtimeWidth + 10))
    let left = (columns - width) / 2 + 1
    let top = max(1, (rows - menu.simulators.count - 4) / 2 + 1)

    var output = "\u{1B}[?2026h\u{1B}_Ga=d,d=A,q=2\u{1B}\\\u{1B}[0m\u{1B}[2J"
    func line(_ offset: Int, _ text: String) { output += "\u{1B}[\(top + offset);\(left)H\(text)\u{1B}[0m" }
    line(0, "\u{1B}[1mBooted simulators")
    if menu.simulators.isEmpty { line(2, "\u{1B}[2mnone, waiting for one to boot") }
    for (index, simulator) in menu.simulators.enumerated() {
      let name = simulator.name.count > nameWidth ? simulator.name.prefix(nameWidth - 1) + "…" : simulator.name[...]
      let padding = String(repeating: " ", count: nameWidth - name.count)
      let runtime = simulator.runtime ?? ""
      let number = index < 9 ? String(index + 1) : " "
      let mark = simulator.udid == menu.current ? "●" : " "
      let style = index == menu.selected ? "\u{1B}[7m" : ""
      let runtimePadding = String(repeating: " ", count: runtimeWidth - runtime.count)
      line(index + 2, "\(style) \(number)  \(name)\(padding)  \(runtime)\(runtimePadding) \(mark) ")
    }
    line(max(1, menu.simulators.count) + 3, "\u{1B}[2m\(hint)")
    output += "\u{1B}[?2026l"
    lock.lock()
    defer { lock.unlock() }
    shown = nil
    phone = nil
    menuRows = top + 1..<top + 1 + menu.simulators.count
    write(output)
  }

  func show(frame: Data) {
    var size = winsize()
    guard ioctl(STDOUT_FILENO, TIOCGWINSZ, &size) == 0, size.ws_col > 0, size.ws_row > 0,
      let source = CGImageSourceCreateWithData(frame as CFData, nil),
      let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
      let imageWidth = properties[kCGImagePropertyPixelWidth] as? Double,
      let imageHeight = properties[kCGImagePropertyPixelHeight] as? Double
    else { return }

    let columns = Int(size.ws_col), rows = Int(size.ws_row)
    // Terminals report points, so twice that fills a Retina display.
    let cellWidth = 2 * (size.ws_xpixel > 0 ? Double(size.ws_xpixel) / Double(columns) : 8)
    let cellHeight = 2 * (size.ws_ypixel > 0 ? Double(size.ws_ypixel) / Double(rows) : 16)
    let scale = min(Double(columns) * cellWidth / imageWidth, Double(rows) * cellHeight / imageHeight)
    let boxColumns = min(columns, Int((imageWidth * scale / cellWidth).rounded(.up)))
    let boxRows = min(rows, Int((imageHeight * scale / cellHeight).rounded(.up)))

    // The terminal's GPU does the scaling; a small pane only gets a cheaper decode.
    let subsampling = scale <= 0.25 ? 4 : scale <= 0.5 ? 2 : 1
    let options = [kCGImageSourceSubsampleFactor: subsampling, kCGImageSourceShouldCache: false] as [CFString: Any]
    guard let image = CGImageSourceCreateImageAtIndex(source, 0, options as CFDictionary) else { return }
    let width = image.width, height = image.height
    let pixelScale = scale * Double(subsampling)
    let pixelWidth = max(width, Int(Double(boxColumns) * cellWidth / pixelScale))
    let pixelHeight = max(height, Int(Double(boxRows) * cellHeight / pixelScale))

    sequence += 1
    let name = memoryName
    let length = pixelWidth * pixelHeight * 4
    let descriptor = shm_create(name)
    guard descriptor >= 0 else { return }
    defer {
      Darwin.close(descriptor)
      shm_unlink(name)
    }
    guard ftruncate(descriptor, off_t(length)) == 0,
      let memory = mmap(nil, length, PROT_READ | PROT_WRITE, MAP_SHARED, descriptor, 0), memory != MAP_FAILED
    else { return }
    defer { munmap(memory, length) }
    guard let context = CGContext(
      data: memory, width: pixelWidth, height: pixelHeight, bitsPerComponent: 8, bytesPerRow: pixelWidth * 4,
      space: image.colorSpace.flatMap { $0.model == .rgb ? $0 : nil } ?? CGColorSpace(name: CGColorSpace.sRGB)!,
      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
    else { return }
    let target = CGRect(
      x: (pixelWidth - width) / 2, y: (pixelHeight - height) / 2, width: width, height: height)
    context.interpolationQuality = .none
    context.setBlendMode(.copy)
    context.draw(image, in: target)
    clearCorners(of: target, in: context)

    let id = sequence % 2 + 1
    let column = (columns - boxColumns) / 2 + 1, row = (rows - boxRows) / 2 + 1
    let payload = Data(name.utf8).base64EncodedString()
    while acknowledged.wait(timeout: .now()) == .success {}
    lock.lock()
    var output = "\u{1B}[?2026h\u{1B}[\(row);\(column)H"
    if shown == nil { output += "\u{1B}[2J" }
    output += "\u{1B}_Ga=T,t=s,f=32,s=\(pixelWidth),v=\(pixelHeight),S=\(length),i=\(id),p=1,"
    output += "c=\(boxColumns),r=\(boxRows),C=1;\(payload)\u{1B}\\"
    if let shown, shown != id { output += "\u{1B}_Ga=d,d=I,i=\(shown),q=2\u{1B}\\" }
    output += "\u{1B}[?2026l"
    write(output)
    shown = id
    menuRows = nil
    let columnsPerPixel = Double(boxColumns) / Double(pixelWidth), rowsPerPixel = Double(boxRows) / Double(pixelHeight)
    phone = CGRect(
      x: Double(column - 1) + Double(target.minX) * columnsPerPixel,
      y: Double(row - 1) + Double(target.minY) * rowsPerPixel,
      width: Double(width) * columnsPerPixel, height: Double(height) * rowsPerPixel)
    frames += 1
    lock.unlock()
    // The terminal answers once it has read the shared memory, which is then safe to remove.
    _ = acknowledged.wait(timeout: .now() + 1)
  }
}

/// Rounds the screen like the device's glass, which the stream leaves square.
func clearCorners(of screen: CGRect, in context: CGContext) {
  let shortSide = min(screen.width, screen.height)
  let isFullScreenPhone = shortSide / max(screen.width, screen.height) < 0.5
  let radius = shortSide * (isFullScreenPhone ? 0.15 : 0.02)
  context.setBlendMode(.clear)
  for (x, inwardX) in [(screen.minX, radius), (screen.maxX, -radius)] {
    for (y, inwardY) in [(screen.minY, radius), (screen.maxY, -radius)] {
      let corner = CGPoint(x: x, y: y)
      context.move(to: corner)
      context.addLine(to: CGPoint(x: x + inwardX, y: y))
      context.addArc(tangent1End: corner, tangent2End: CGPoint(x: x, y: y + inwardY), radius: radius)
      context.closePath()
      context.fillPath()
    }
  }
}

let usage = """
  usage: simstream [--stats] [simulator name or UDID]
  Mirrors a booted simulator in a terminal with kitty graphics.
  Click taps, drag swipes, h goes Home. s picks another booted simulator, q quits.
  """
var arguments = Array(CommandLine.arguments.dropFirst())
if arguments.contains("-h") || arguments.contains("--help") {
  print(usage)
  exit(0)
}
let stats = arguments.contains("--stats")
arguments.removeAll { $0 == "--stats" }
guard arguments.count < 2, isatty(STDIN_FILENO) == 1, isatty(STDOUT_FILENO) == 1 else {
  fputs(usage + "\n", stderr)
  exit(1)
}

let slot = ContentSlot()
let screen = Screen()
let capture = Capture(wanted: arguments.first, slot: slot)
let started = Date()

func quit() -> Never {
  screen.releaseMemory()
  // Exiting blocks while the terminal has output that a closed pane never reads.
  DispatchQueue.global().asyncAfter(deadline: .now() + 0.5) {
    tcflush(STDOUT_FILENO, TCIOFLUSH)
    _exit(0)
  }
  screen.close()
  if stats {
    let seconds = Date().timeIntervalSince(started)
    print(String(format: "%d frames in %.1fs, %.1f fps", screen.frames, seconds, Double(screen.frames) / seconds))
  }
  exit(0)
}

screen.open()
signal(SIGPIPE, SIG_IGN)
let signals = [SIGTERM, SIGHUP, SIGINT, SIGWINCH].map { number in
  signal(number, SIG_IGN)
  let source = DispatchSource.makeSignalSource(signal: number, queue: .global())
  source.setEventHandler {
    if number == SIGWINCH { slot.invalidate() } else { quit() }
  }
  source.resume()
  return source
}

Thread.detachNewThread { capture.run() }
Thread.detachNewThread {
  while true {
    let content = slot.next()
    autoreleasepool {
      switch content {
      case .frame(let data): screen.show(frame: data)
      case .message(let text): screen.show(message: text)
      case .menu(let menu): screen.show(menu: menu)
      case nil: break
      }
    }
  }
}

/// The simulator list, open while `menu` is set.
final class Picker: @unchecked Sendable {
  private let lock = NSLock()
  private var menu: Menu?
  private var opened = 0

  var isOpen: Bool { lock.withLock { menu != nil } }

  func open() {
    change { $0 = Menu(capture.booted, current: capture.current) }
    let session = lock.withLock { () -> Int in
      opened += 1
      return opened
    }
    Thread.detachNewThread { [self] in
      while lock.withLock({ menu != nil && opened == session }) {
        let booted = Simulator.booted()
        change { $0?.update(booted, current: capture.current) }
        sleep(1)
      }
    }
  }

  func close() { change { $0 = nil } }
  func move(by step: Int) { change { $0?.move(by: step) } }

  func choose(_ index: Int? = nil) {
    let simulator = lock.withLock { () -> Simulator? in
      guard let menu, menu.simulators.indices.contains(index ?? menu.selected) else { return nil }
      return menu.simulators[index ?? menu.selected]
    }
    guard let simulator else { return }
    capture.pick(simulator)
    close()
  }

  private func change(_ edit: (inout Menu?) -> Void) {
    lock.withLock {
      let wasOpen = menu != nil
      edit(&menu)
      if wasOpen || menu != nil { slot.show(menu) }
    }
  }
}

/// Sends one finger's touches to the simulator-server being streamed from.
final class Finger: @unchecked Sendable {
  private enum Phase: String { case down = "Down", move = "Move", up = "Up" }

  private let queue = DispatchQueue(label: "simstream.touch", qos: .userInteractive)
  private var socket: URLSessionWebSocketTask?
  private var port: UInt16?
  private var pressed: Date?
  private var last = CGPoint.zero
  // Injected touches don't trigger the Home gesture, so a drag up from the bottom edge is held back for goHome.
  private var homeDrag: CGPoint?
  private var sequence = 0

  func press(_ point: CGPoint) {
    queue.async { [self] in
      guard pressed == nil, homeDrag == nil, let port = capture.port, connect(to: port) else { return }
      if point.y > 0.985 {
        homeDrag = point
      } else {
        begin(point)
      }
    }
  }

  func drag(_ point: CGPoint) {
    queue.async { [self] in
      if let start = homeDrag, abs(point.x - start.x) > 0.1 {
        homeDrag = nil
        begin(start)
      }
      if pressed != nil { send(.move, point) }
    }
  }

  func lift(_ point: CGPoint? = nil) {
    queue.async { [self] in
      if let start = homeDrag {
        homeDrag = nil
        if let point, point.y < 0.9 { return pressHome() }
        begin(start)
      }
      guard let pressed else { return }
      // iOS drops a tap shorter than this, which a trackpad's tap to click sends.
      let remaining = 0.05 + pressed.timeIntervalSinceNow
      if remaining > 0 { Thread.sleep(forTimeInterval: remaining) }
      send(.up, point ?? last)
      self.pressed = nil
    }
  }

  func goHome() {
    queue.async { [self] in
      if let port = capture.port, connect(to: port) { pressHome() }
    }
  }

  private func begin(_ point: CGPoint) {
    pressed = Date()
    send(.down, point)
  }

  private func pressHome() {
    for direction in ["Down", "Up"] {
      send(#""cmd":"button","button":"home","direction":"\#(direction)""#)
      Thread.sleep(forTimeInterval: 0.05)
    }
  }

  private func connect(to port: UInt16) -> Bool {
    if self.port == port, let socket, socket.state == .running { return true }
    socket?.cancel()
    guard let url = URL(string: "ws://127.0.0.1:\(port)/ws") else { return false }
    let socket = URLSession.shared.webSocketTask(with: url)
    self.socket = socket
    self.port = port
    socket.resume()
    drain(socket)
    return true
  }

  private func drain(_ socket: URLSessionWebSocketTask) {
    socket.receive { [weak self] result in
      guard case .success = result else { return socket.cancel() }
      self?.drain(socket)
    }
  }

  private func send(_ phase: Phase, _ point: CGPoint) {
    last = CGPoint(x: min(1, max(0, point.x)), y: min(1, max(0, point.y)))
    send(#""cmd":"touch","type":"\#(phase.rawValue)","x":\#(last.x),"y":\#(last.y),"second_x":null,"second_y":null"#)
  }

  private func send(_ fields: String) {
    sequence += 1
    socket?.send(.string(#"{"id":"\#(sequence)",\#(fields)}"#)) { _ in }
  }
}

enum Key {
  case up, down, enter, escape, acknowledgement
  case press(x: Int, y: Int), drag(x: Int, y: Int), lift(x: Int, y: Int)
  case reportsPixels(Bool)
  case character(Character)
}

/// Splits terminal input into keys, mouse events and the terminal's replies.
struct KeyReader {
  private var pending: [UInt8] = []

  /// Returns nil once the terminal is gone.
  mutating func next() -> Key? {
    while true {
      guard let byte = take() else { return nil }
      guard byte == 0x1B else {
        if byte == 13 || byte == 10 { return .enter }
        return .character(Character(UnicodeScalar(byte)))
      }
      guard hasMore() else { return .escape }
      switch take() {
      case UInt8(ascii: "_"):
        var previous: UInt8 = 0
        while let byte = take() {
          if previous == 0x1B, byte == UInt8(ascii: "\\") { return .acknowledgement }
          previous = byte
        }
      case UInt8(ascii: "O"):
        if let key = arrow(take()) { return key }
      case UInt8(ascii: "["):
        var parameters: [UInt8] = []
        while let byte = take() {
          guard (0x40...0x7E).contains(byte) else {
            parameters.append(byte)
            continue
          }
          if let key = arrow(byte) ?? report(String(decoding: parameters, as: UTF8.self), final: byte) { return key }
          break
        }
      default: break
      }
    }
  }

  private func arrow(_ byte: UInt8?) -> Key? {
    switch byte {
    case UInt8(ascii: "A"): .up
    case UInt8(ascii: "B"): .down
    default: nil
    }
  }

  private func report(_ parameters: String, final: UInt8) -> Key? {
    if final == UInt8(ascii: "y"), parameters.hasPrefix("?1016;") {
      return .reportsPixels(parameters == "?1016;1$")
    }
    let values = parameters.dropFirst().split(separator: ";").compactMap { Int($0) }
    guard parameters.hasPrefix("<"), values.count == 3 else { return nil }
    let leftButton = 0, leftDrag = 32
    switch (values[0], final) {
    case (leftButton, UInt8(ascii: "M")): return .press(x: values[1], y: values[2])
    case (leftDrag, UInt8(ascii: "M")): return .drag(x: values[1], y: values[2])
    case (leftButton, UInt8(ascii: "m")), (leftDrag, UInt8(ascii: "m")): return .lift(x: values[1], y: values[2])
    default: return nil
    }
  }

  private mutating func take() -> UInt8? {
    if pending.isEmpty {
      var buffer = [UInt8](repeating: 0, count: 1024)
      let count = read(STDIN_FILENO, &buffer, buffer.count)
      guard count > 0 else { return nil }
      pending = Array(buffer[..<count])
    }
    return pending.removeFirst()
  }

  // A lone Esc has nothing after it; a sequence arrives together.
  private func hasMore() -> Bool {
    var descriptor = pollfd(fd: STDIN_FILENO, events: Int16(POLLIN), revents: 0)
    return !pending.isEmpty || poll(&descriptor, 1, 30) > 0
  }
}

let picker = Picker()
let finger = Finger()
var keys = KeyReader()
var reportsPixels = false

func press(_ cell: CGPoint) {
  if picker.isOpen {
    if let index = screen.menuIndex(cell) { picker.choose(index) }
  } else if let point = screen.phonePoint(cell),
    // Swipes from an edge often start just outside it.
    (-0.03...1.03).contains(point.x), (-0.02...1.02).contains(point.y) {
    finger.press(point)
  }
}

while let key = keys.next() {
  switch key {
  case .acknowledgement: screen.acknowledge()
  case .character("q"), .character("Q"), .character("\u{3}"): quit()
  case .reportsPixels(let isOn): reportsPixels = isOn
  case .press(let x, let y): press(screen.cell(x: x, y: y, inPixels: reportsPixels))
  case .drag(let x, let y):
    if let point = screen.phonePoint(screen.cell(x: x, y: y, inPixels: reportsPixels)) { finger.drag(point) }
  case .lift(let x, let y): finger.lift(screen.phonePoint(screen.cell(x: x, y: y, inPixels: reportsPixels)))
  case .character("s") where !picker.isOpen:
    finger.lift()
    picker.open()
  case .character("h") where !picker.isOpen: finger.goHome()
  case .down, .character("j"), .character("s"): picker.move(by: 1)
  case .up, .character("k"): picker.move(by: -1)
  case .enter: picker.choose()
  case .escape: picker.close()
  case .character(let character):
    if let number = character.wholeNumberValue, number > 0 { picker.choose(number - 1) }
  }
}
quit()
