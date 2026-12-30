import Foundation
@testable import ZephyrKit

/// Seeded workout files for the import goldens: Zwift XML with every block in mixed case, course files in every unit,
/// and FIT workouts with every duration and target type.
enum WorkoutFileGenerators {
  static func zwo(_ rng: inout Golden.Seeded) -> String {
    func name(_ text: String) -> String {
      switch rng.int(0...2) {
      case 0: text.lowercased()
      case 1: text
      default: text.uppercased()
      }
    }
    func power() -> String { String(format: "%.2f", Double(rng.int(8...36)) * 0.05) }
    func cadence() -> String { rng.chance(0.3) ? " \(name("Cadence"))=\"\(rng.int(55...110))\"" : "" }
    func duration() -> Int { rng.pick([15, 20, 30, 45, 60, 90, 120, 180, 240, 300, 600, 900]) }
    func events(_ limit: Int) -> [String] {
      (0..<rng.int(0...2)).map { _ in
        let offset = rng.int(0...(limit + 30))
        let message = rng.pick(["Go", "Hold it &amp; breathe", "Easy", "30s:sneaky", "{braced}", "Line\none"])
        let tag = name("TextEvent")
        return rng.chance(0.5) ? "<textevent timeoffset=\"\(offset)\" message=\"\(message)\"/>"
          : "<\(tag) \(name("TimeOffset"))=\"\(offset)\">\(message)</\(tag)>"
      }
    }
    var blocks: [String] = []
    for _ in 0..<rng.int(1...9) {
      let d = duration()
      var inner = events(d)
      let element: String
      switch rng.int(0...9) {
      case 0: element = "\(name("Warmup")) Duration=\"\(d)\" PowerLow=\"\(power())\" PowerHigh=\"\(power())\"\(cadence())"
      case 1: element = "\(name("Cooldown")) Duration=\"\(d)\" PowerLow=\"\(power())\" PowerHigh=\"\(power())\""
      case 2: element = "\(name("Ramp")) Duration=\"\(d)\" PowerLow=\"\(power())\" PowerHigh=\"\(power())\""
      case 3: element = "\(name("SteadyState")) \(name("Duration"))=\"\(d)\" \(name("Power"))=\"\(power())\"\(cadence())"
      case 4: element = "SolidState Duration=\"\(d)\" PowerLow=\"\(power())\" PowerHigh=\"\(power())\"\(cadence())"
      case 5: element = "FreeRide Duration=\"\(d)\"\(cadence())"
      case 6: element = "MaxEffort Duration=\"\(rng.pick([10, 15, 20, 30, 60, 120, 240, 400]))\""
      case 7:
        let on = duration(), off = rng.chance(0.2) ? 0 : duration()
        let offPower = rng.chance(0.2) ? "" : " OffPower=\"\(power())\""
        inner = events(on + off)
        element = "\(name("IntervalsT")) Repeat=\"\(rng.int(0...8))\" OnDuration=\"\(on)\" OffDuration=\"\(off)\" "
          + (rng.chance(0.3) ? "PowerOnLow=\"\(power())\" PowerOnHigh=\"\(power())\"" : "OnPower=\"\(power())\"")
          + offPower + cadence() + (rng.chance(0.3) ? " CadenceResting=\"\(rng.int(70...95))\"" : "")
      case 8: element = rng.pick(["Unknown Duration=\"60\"", "SteadyState Power=\"0.5\"", "Ramp Duration=\"60\"",
                                  "SteadyState Duration=\"abc\" Power=\"0.7\"", "IntervalsT Repeat=\"3\""])
      default:
        // Spelled-out sets, to fold.
        let a = "<SteadyState Duration=\"\(duration())\" Power=\"\(power())\"/>"
        let b = "<SteadyState Duration=\"\(duration())\" Power=\"0.50\"/>"
        blocks += Array(repeating: [a, b], count: rng.int(2...4)).flatMap(\.self)
        continue
      }
      blocks.append(inner.isEmpty ? "<\(element)/>" : "<\(element)>\(inner.joined())</\(element.prefix { $0 != " " })>")
    }
    if rng.chance(0.1) { blocks.append("<textevent timeoffset=\"0\" message=\"Loose\"/>") }
    let sport = rng.chance(0.85) ? "" : "<sportType>\(rng.pick(["run", "bike", "Bike", "swim", ""]))</sportType>"
    let title = rng.chance(0.15) ? "" : "<name>\(rng.pick(["Seeded &lt;one&gt;", " Spaced ", "Over-unders", ""]))</name>"
    let head = rng.chance(0.5) ? "<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n<!-- seeded -->\n" : ""
    let newline = rng.chance(0.2) ? "\r\n" : "\n"
    return head + ["<workout_file>", title, "<description>Seeded workout</description>", sport, "<workout>"]
      .joined(separator: newline) + newline + blocks.joined(separator: newline) + newline + "</workout>" + newline
      + "</workout_file>" + newline
  }

  static func course(_ rng: inout Golden.Seeded, mrc: Bool) -> String {
    let time = rng.pick(["MINUTES", "SECONDS", "MS", "MILLISECONDS"])
    let scale = ["MINUTES": 1.0, "SECONDS": 60.0, "MS": 60_000.0, "MILLISECONDS": 60_000.0][time]!
    let target = rng.pick(mrc ? ["PERCENT", "PERCENT", ""] : ["WATTS", "WATTS", ""])
    var lines = ["[COURSE HEADER]", "VERSION = 2", "DESCRIPTION = Seeded \(mrc ? "MRC" : "ERG")"]
    if rng.chance(0.6) { lines.append("FILE NAME = Seeded course \(rng.int(1...99)).\(mrc ? "mrc" : "erg")") }
    if !mrc, rng.chance(0.6) { lines.append("FTP = \(rng.int(180...320))") }
    lines += ["\(time) \(target)".trimmingCharacters(in: .whitespaces), "[END COURSE HEADER]", "; a comment", "[COURSE DATA]"]
    let ftp = 250.0
    var t = 0.0
    var value = Double(rng.int(10...20)) * 5
    func written(_ v: Double) -> String {
      let n = mrc || target == "PERCENT" ? v : (v / 100 * ftp).rounded()
      return String(format: n == n.rounded() ? "%.0f" : "%.2f", n)
    }
    let separator = rng.pick(["\t", " ", ", "])
    lines.append("\(String(format: "%.2f", t * scale))\(separator)\(written(value))")
    for _ in 0..<rng.int(2...14) {
      let minutes = Double(rng.int(1...20)) * 0.25
      switch rng.int(0...2) {
      case 0:
        // A step: same time, new target.
        value = Double(rng.int(8...30)) * 5
        lines.append("\(String(format: "%.2f", t * scale))\(separator)\(written(value))")
        t += minutes
      case 1:
        t += minutes
      default:
        value = Double(rng.int(8...30)) * 5
        t += minutes
      }
      lines.append("\(String(format: "%.2f", t * scale))\(separator)\(written(value))")
    }
    lines.append("[END COURSE DATA]")
    if rng.chance(0.4) {
      lines.append("[COURSE TEXT]")
      for _ in 0..<rng.int(1...3) { lines.append("\(rng.int(0...Int(t * 60) + 60))\t\(rng.pick(["Go", "Ease off", "Done"]))\t10") }
      lines.append("[END COURSE TEXT]")
    }
    return lines.joined(separator: rng.chance(0.2) ? "\r\n" : "\n") + "\n"
  }

  // MARK: - FIT

  /// A FIT workout file as `make-fit.py` writes them: file id, workout, then steps.
  static func fit(_ rng: inout Golden.Seeded) -> Data {
    var body = Data()
    func define(_ local: UInt8, _ global: UInt16, _ fields: [(UInt8, UInt8, UInt8)], big: Bool) {
      body += [0x40 | local, 0, big ? 1 : 0]
      body += big ? [UInt8(global >> 8), UInt8(global & 0xFF)] : [UInt8(global & 0xFF), UInt8(global >> 8)]
      body.append(UInt8(fields.count))
      for f in fields { body += [f.0, f.1, f.2] }
    }
    func data(_ local: UInt8, _ fields: [(UInt8, UInt8, UInt8)], _ values: [UInt8: Any], big: Bool) {
      body.append(local)
      for (number, size, kind) in fields {
        if kind == 0x07 {
          let raw = Array(((values[number] as? String) ?? "").utf8.prefix(Int(size) - 1))
          body += raw + Array(repeating: 0, count: Int(size) - raw.count)
          continue
        }
        let invalid: UInt64 = kind == 0x8C ? 0 : (size == 1 ? 0xFF : size == 2 ? 0xFFFF : 0xFFFF_FFFF)
        let v = (values[number] as? Int).map { UInt64($0) } ?? invalid
        let bytes = (0..<Int(size)).map { UInt8((v >> (8 * UInt64($0))) & 0xFF) }
        body += big ? bytes.reversed() : bytes
      }
    }
    let fileID: [(UInt8, UInt8, UInt8)] = [(0, 1, 0x00), (1, 2, 0x84)]
    let workout: [(UInt8, UInt8, UInt8)] = [(4, 1, 0x00), (8, 32, 0x07), (17, 64, 0x07)]
    let step: [(UInt8, UInt8, UInt8)] = [(254, 2, 0x84), (0, 16, 0x07), (1, 1, 0x00), (2, 4, 0x86), (3, 1, 0x00), (4, 4, 0x86),
                                         (5, 4, 0x86), (6, 4, 0x86), (7, 1, 0x00), (8, 32, 0x07), (19, 1, 0x00), (21, 4, 0x86),
                                         (22, 4, 0x86)]
    let big = rng.chance(0.3)
    define(0, 0, fileID, big: false)
    data(0, fileID, [0: rng.chance(0.95) ? 5 : 4, 1: 255], big: false)
    define(1, 26, workout, big: false)
    data(1, workout, [4: rng.chance(0.85) ? rng.pick([2, 2, 0]) : rng.pick([1, 5, 11, 10, 7]), 8: rng.pick(["Seeded FIT", "", " Spaced "]),
                      17: rng.pick(["", "A seeded FIT workout."])], big: false)
    define(2, 27, step, big: big)
    let count = rng.int(1...10)
    for index in 0..<count {
      var v: [UInt8: Any] = [254: index, 7: rng.pick([0, 0, 1, 2, 3, 4, 5])]
      if rng.chance(0.2) { v[0] = rng.pick(["Over", "Under", "Spin"]) }
      if rng.chance(0.15) { v[8] = rng.pick(["Smooth", "Hard"]) }
      if index > 0, rng.chance(0.18) {
        v[1] = rng.pick([6, 6, 7, 8, 9, 11, 17])
        v[2] = rng.chance(0.9) ? rng.int(0...index) : 99
        v[4] = v[1] as! Int == 7 ? rng.pick([300_000, 600_000]) : v[1] as! Int == 8 ? rng.pick([100_000, 200_000]) : rng.int(2...5)
      } else {
        let type = rng.pick([0, 0, 0, 0, 28, 1, 5, 2, 3])
        v[1] = type
        if rng.chance(0.92) {
          v[2] = type == 1 ? rng.int(1...40) * 25_000 : rng.int(1...40) * 15_000
        }
        let target = rng.pick([4, 4, 4, 2, 1, 3, 0, 5, 6, 11, 7])
        v[3] = target
        switch rng.int(0...2) {
        case 0: v[4] = rng.int(0...8)
        case 1:
          let base = target == 1 ? rng.pick([0, 100]) : rng.pick([0, 1000])
          v[5] = base + rng.int(5...30) * 5
          v[6] = base + rng.int(5...30) * 5
        default: v[4] = 0
        }
        if rng.chance(0.2) {
          v[19] = rng.pick([3, 3, 1])
          v[21] = rng.pick([0, 80, 85])
          v[22] = rng.pick([0, 90, 100])
        }
      }
      data(2, step, v, big: big)
    }
    var header = Data([14, 0x20]) + [UInt8(2132 & 0xFF), UInt8(2132 >> 8)]
    header += withUnsafeBytes(of: UInt32(body.count).littleEndian) { Data($0) } + Data(".FIT".utf8)
    let headerCRC = crc(header)
    header += [UInt8(headerCRC & 0xFF), UInt8(headerCRC >> 8)]
    let file = header + body
    let fileCRC = Self.crc(file)
    return file + [UInt8(fileCRC & 0xFF), UInt8(fileCRC >> 8)]
  }

  /// FIT's CRC-16, nibble by nibble.
  private static func crc(_ bytes: Data) -> UInt16 {
    let table: [UInt16] = [0x0000, 0xCC01, 0xD801, 0x1400, 0xF001, 0x3C00, 0x2800, 0xE401,
                           0xA001, 0x6C00, 0x7800, 0xB401, 0x5000, 0x9C01, 0x8801, 0x4400]
    var crc: UInt16 = 0
    for byte in bytes {
      for nibble in [byte & 0xF, byte >> 4] {
        let tmp = table[Int(crc & 0xF)]
        crc = (crc >> 4) & 0x0FFF
        crc = crc ^ tmp ^ table[Int(nibble)]
      }
    }
    return crc
  }
}
