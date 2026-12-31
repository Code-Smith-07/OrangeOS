import Foundation

// ORHB v1: magic[4], version:u8, flags:u8, method:u16, request:u32,
// payload length:u32. Integers little endian. 4 KiB payload cap for read-only v1.
public enum WireError: Error { case malformed, oversized, authentication, sequence }
public struct Frame: Equatable {
    public let flags: UInt8
    public let method: UInt16
    public let request: UInt32
    public let payload: Data
    public init(flags: UInt8 = 0, method: UInt16, request: UInt32, payload: Data = Data()) {
        self.flags = flags; self.method = method; self.request = request; self.payload = payload
    }
    public func encoded() throws -> Data {
        guard payload.count <= 4096 else { throw WireError.oversized }
        var bytes: [UInt8] = [79,82,72,66,1,flags]
        for i in 0..<2 { bytes.append(UInt8(truncatingIfNeeded: method >> (i*8))) }
        for v in [request, UInt32(payload.count)] {
            for i in 0..<4 { bytes.append(UInt8(truncatingIfNeeded: v >> (i*8))) }
        }
        return Data(bytes) + payload
    }
}

public struct Decoder {
    private var bytes = [UInt8]()
    public init() {}
    // Feed byte-by-byte so concatenated valid frames never require an unbounded
    // accumulation. Oversized declared lengths are rejected at the header.
    public mutating func feed(_ data: Data) throws -> [Frame] {
        guard data.count <= 8192 else { throw WireError.oversized }
        var frames: [Frame] = []
        for byte in data {
            bytes.append(byte)
            if bytes.count < 16 { continue }
            guard Array(bytes[0..<4]) == [79,82,72,66], bytes[4] == 1,
                  bytes[5] <= 2 else { throw WireError.malformed }
            func u32(_ p: Int) -> UInt32 {
                (0..<4).reduce(UInt32(0)) { $0 | UInt32(bytes[p+$1]) << ($1*8) }
            }
            let length = Int(u32(12))
            guard length <= 4096 else { throw WireError.oversized }
            if bytes.count == 16 + length {
                frames.append(Frame(flags: bytes[5], method: UInt16(bytes[6]) | UInt16(bytes[7]) << 8,
                                    request: u32(8), payload: Data(bytes.dropFirst(16))))
                bytes.removeAll(keepingCapacity: true)
            }
        }
        return frames
    }
}

public struct Session {
    private let token: Data
    private var authenticated = false
    private var lastRequest: UInt32 = 0
    private let hardware: (() -> HardwareSnapshot)?
    private let audioControl: ((UInt32, UInt32) -> String)?
    private let brightnessControl: ((UInt32, UInt32) -> String)?
    private let wifiControl: ((Bool) -> String)?
    private let bluetoothControl: ((Bool) -> String)?
    /// Clipboard: the Mac's text when it changed since `known` (change, whole
    /// length, the bytes from `offset`), and a new text for the Mac.
    public typealias ClipboardPart = (change: UInt32, total: UInt32, bytes: Data)
    private let clipboardRead: ((UInt32, UInt32) -> ClipboardPart?)?
    private let clipboardWrite: ((UInt32, UInt32, Data) -> String)?
    public static let clipboardLimit = 256 * 1024
    private var hasControls: Bool { clipboardRead != nil || audioControl != nil || brightnessControl != nil || wifiControl != nil || bluetoothControl != nil }
    public init(token: Data, hardware: (() -> HardwareSnapshot)? = nil, audioControl: ((UInt32, UInt32) -> String)? = nil, brightnessControl: ((UInt32, UInt32) -> String)? = nil,
                wifiControl: ((Bool) -> String)? = nil, bluetoothControl: ((Bool) -> String)? = nil,
                clipboardRead: ((UInt32, UInt32) -> ClipboardPart?)? = nil, clipboardWrite: ((UInt32, UInt32, Data) -> String)? = nil) throws {
        guard token.count == 64, token.allSatisfy({ (48...57).contains($0) || (97...102).contains($0) }) else {
            throw WireError.authentication
        }
        self.token = token
        self.hardware = hardware
        self.audioControl = audioControl
        self.brightnessControl = brightnessControl
        self.wifiControl = wifiControl
        self.bluetoothControl = bluetoothControl
        self.clipboardRead = clipboardRead
        self.clipboardWrite = clipboardWrite
    }
    public mutating func respond(_ frame: Frame, now: Date = Date()) throws -> Frame {
        guard frame.flags == 0, frame.request > lastRequest else { throw WireError.sequence }
        lastRequest = frame.request
        if !authenticated {
            guard frame.method == 1, frame.payload.count == token.count else { throw WireError.authentication }
            var difference: UInt8 = 0
            for (a,b) in zip(frame.payload, token) { difference |= a ^ b }
            guard difference == 0 else { throw WireError.authentication }
            authenticated = true
            return try reply(frame, ["status":"ready", "protocol":1, "mode": hasControls ? "host_consent" : "read_only"])
        }
        if frame.method == 6 || frame.method == 7 {
            guard frame.payload.count == 12 else { return try reply(frame, ["error":"invalid_argument"], error: true) }
            let bytes = Array(frame.payload)
            func number(_ offset: Int) -> UInt32 { (0..<4).reduce(0) { $0 | UInt32(bytes[offset+$1]) << ($1*8) } }
            let operation = number(0), percent = number(4), device = number(8)
            guard operation == 1, percent <= 100, (frame.method != 7 || percent >= 5), device != 0 else { return try reply(frame, ["error":"invalid_argument"], error: true) }
            guard let control = frame.method == 6 ? audioControl : brightnessControl else { return try reply(frame, ["error":"permission_denied"], error: true) }
            let result = control(device, percent)
            return try reply(frame, ["status": result], error: result != "applied")
        }
        if frame.method == 8 || frame.method == 9 {
            // Radio power: operation 1, then 0 (off) or 1 (on), then 1.
            guard frame.payload.count == 12 else { return try reply(frame, ["error":"invalid_argument"], error: true) }
            let bytes = Array(frame.payload)
            func number(_ offset: Int) -> UInt32 { (0..<4).reduce(0) { $0 | UInt32(bytes[offset+$1]) << ($1*8) } }
            guard number(0) == 1, number(4) <= 1, number(8) == 1 else { return try reply(frame, ["error":"invalid_argument"], error: true) }
            guard let control = frame.method == 8 ? wifiControl : bluetoothControl else { return try reply(frame, ["error":"permission_denied"], error: true) }
            let result = control(number(4) == 1)
            return try reply(frame, ["status": result], error: result != "applied")
        }
        if frame.method == 10 || frame.method == 11 {
            // 10: known change, offset; answered with change, whole length and
            // up to 4000 bytes of text. 11: whole length, offset, bytes.
            let bytes = Array(frame.payload)
            guard bytes.count >= 8, frame.method == 11 || bytes.count == 8 else { return try reply(frame, ["error":"invalid_argument"], error: true) }
            func number(_ offset: Int) -> UInt32 { (0..<4).reduce(0) { $0 | UInt32(bytes[offset+$1]) << ($1*8) } }
            if frame.method == 10 {
                guard let part = clipboardRead?(number(0), number(4)) else { return try reply(frame, ["error":"permission_denied"], error: true) }
                guard part.bytes.count <= 4000 else { return try reply(frame, ["error":"unavailable"], error: true) }
                var payload = Data()
                for v in [part.change, part.total] { for i in 0..<4 { payload.append(UInt8(truncatingIfNeeded: v >> (i*8))) } }
                return Frame(flags: 1, method: 10, request: frame.request, payload: payload + part.bytes)
            }
            let total = number(0), offset = number(4), text = Data(bytes.dropFirst(8))
            guard total <= Self.clipboardLimit, offset <= total, text.count <= Int(total - offset) else { return try reply(frame, ["error":"invalid_argument"], error: true) }
            let result = clipboardWrite?(total, offset, text) ?? "permission_denied"
            return try reply(frame, ["status": result], error: result != "applied" && result != "more")
        }
        guard frame.payload.isEmpty else { return try reply(frame, ["error":"invalid_argument"], error: true) }
        switch frame.method {
        case 2:
            var operations = ["host.capabilities", "host.snapshot", "host.ping"]
            if hardware != nil { operations.append("host.hardware") }
            if audioControl != nil { operations.append("audio.set_volume") }
            if brightnessControl != nil { operations.append("display.set_brightness") }
            if wifiControl != nil { operations.append("wifi.set_power") }
            if bluetoothControl != nil { operations.append("bluetooth.set_power") }
            if clipboardRead != nil { operations.append("clipboard.share") }
            func control(_ present: Bool) -> String { present ? "host_consent_required" : "disabled" }
            let capabilities: [String: Any] = [
                "provider": "macos", "mode": hasControls ? "host_consent" : "read_only",
                "operations": operations,
                "hardware_readback": hardware == nil ? "not_implemented" : "available",
                "wifi_control": control(wifiControl != nil), "bluetooth_control": control(bluetoothControl != nil),
                "brightness_control": control(brightnessControl != nil), "audio_control": control(audioControl != nil), "clipboard": control(clipboardRead != nil),
                "capture": "disabled", "host_mutations": hasControls ? "controls_require_live_host_grants" : "denied",
            ]
            return try reply(frame, capabilities)
        case 3:
            return try reply(frame, ["provider":"macos", "unix_seconds":Int64(now.timeIntervalSince1970),
                "timezone":TimeZone.current.identifier,
                "utc_offset_seconds":TimeZone.current.secondsFromGMT(for: now),
                "os_version":ProcessInfo.processInfo.operatingSystemVersionString])
        case 4: return try reply(frame, ["status":"pong"])
        case 5:
            guard let hardware else { return try reply(frame, ["error":"unavailable"], error: true) }
            let encoder = JSONEncoder(); encoder.outputFormatting = [.sortedKeys]
            return Frame(flags: 1, method: frame.method, request: frame.request, payload: try encoder.encode(hardware().aged(now: now)))
        default: return try reply(frame, ["error":"method_denied"], error: true)
        }
    }
    private func reply(_ f: Frame, _ object: [String:Any], error: Bool = false) throws -> Frame {
        Frame(flags: error ? 2 : 1, method: f.method, request: f.request,
              payload: try JSONSerialization.data(withJSONObject: object, options: [.sortedKeys]))
    }
}
