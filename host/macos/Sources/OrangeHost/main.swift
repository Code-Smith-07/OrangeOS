import Darwin
import Foundation
import HostProtocol
import HostHardware
import AppKit
import CoreBluetooth

enum RunError: Error { case arguments, unsafePath, connection, io }

func readToken(_ path: String) throws -> Data {
    var info = stat()
    guard lstat(path, &info) == 0, info.st_uid == getuid(),
          info.st_mode & S_IFMT == S_IFREG, info.st_mode & 0o077 == 0,
          info.st_size == 64 else { throw RunError.unsafePath }
    let fd = open(path, O_RDONLY | O_NOFOLLOW)
    guard fd >= 0 else { throw RunError.unsafePath }
    defer { close(fd) }
    var verified = stat()
    guard fstat(fd, &verified) == 0, verified.st_ino == info.st_ino,
          verified.st_dev == info.st_dev else { throw RunError.unsafePath }
    var bytes = [UInt8](repeating: 0, count: 64)
    guard read(fd, &bytes, bytes.count) == 64 else { throw RunError.io }
    return Data(bytes)
}

func connectSocket(_ path: String) throws -> Int32 {
    var parent = stat()
    let dir = URL(fileURLWithPath:path).deletingLastPathComponent().path
    guard lstat(dir, &parent) == 0, parent.st_uid == getuid(),
          parent.st_mode & S_IFMT == S_IFDIR, parent.st_mode & 0o077 == 0 else { throw RunError.unsafePath }
    var info = stat()
    guard lstat(path, &info) == 0 else { throw RunError.connection }
    guard info.st_uid == getuid(), info.st_mode & S_IFMT == S_IFSOCK else { throw RunError.unsafePath }
    let fd = socket(AF_UNIX, SOCK_STREAM, 0)
    guard fd >= 0 else { throw RunError.connection }
    var address = sockaddr_un()
    address.sun_family = sa_family_t(AF_UNIX)
    address.sun_len = UInt8(MemoryLayout<sockaddr_un>.size)
    let utf8 = Array(path.utf8CString)
    guard utf8.count <= MemoryLayout.size(ofValue:address.sun_path) else { close(fd); throw RunError.unsafePath }
    withUnsafeMutableBytes(of: &address.sun_path) { raw in
        for (i,c) in utf8.enumerated() { raw[i] = UInt8(bitPattern:c) }
    }
    let result = withUnsafePointer(to:&address) { p in
        p.withMemoryRebound(to:sockaddr.self,capacity:1) { connect(fd,$0,socklen_t(MemoryLayout<sockaddr_un>.size)) }
    }
    guard result == 0 else { close(fd); throw RunError.connection }
    var yes: Int32 = 1
    _ = setsockopt(fd,SOL_SOCKET,SO_NOSIGPIPE,&yes,socklen_t(MemoryLayout.size(ofValue:yes)))
    var timeout = timeval(tv_sec:2,tv_usec:0)
    _ = setsockopt(fd,SOL_SOCKET,SO_SNDTIMEO,&timeout,socklen_t(MemoryLayout.size(ofValue:timeout)))
    _ = setsockopt(fd,SOL_SOCKET,SO_RCVTIMEO,&timeout,socklen_t(MemoryLayout.size(ofValue:timeout)))
    return fd
}

func serve(_ fd: Int32, token: Data, monitor: HardwareMonitor, consent: AudioConsent?, brightness: BrightnessConsent?, wifi: RadioConsent?, bluetooth: RadioConsent?, clipboard: ClipboardShare?) throws {
    var decoder = Decoder()
    var session = try Session(token:token, hardware: { monitor.current() }, audioControl: consent.map { grant in
        { device, percent in grant.apply(device: device, percent: percent) }
    }, brightnessControl: brightness.map { grant in
        { display, percent in grant.apply(display: display, percent: percent) }
    }, wifiControl: wifi.map { grant in { on in grant.apply(on: on) } },
       bluetoothControl: bluetooth.map { grant in { on in grant.apply(on: on) } },
       clipboardRead: clipboard.map { share in { known, offset in share.read(known: known, offset: offset) } },
       clipboardWrite: clipboard.map { share in { total, offset, bytes in share.write(total: total, offset: offset, bytes: bytes) } })
    var input = [UInt8](repeating:0,count:4096)
    var period = ProcessInfo.processInfo.systemUptime
    var count = 0
    while true {
        let n = read(fd,&input,input.count)
        if n == 0 { return }
        if n < 0 {
            if errno == EINTR || errno == EAGAIN { continue }
            throw RunError.io
        }
        for frame in try decoder.feed(Data(input.prefix(n))) {
            let now = ProcessInfo.processInfo.systemUptime
            if now - period >= 1 { period = now; count = 0 }
            count += 1
            guard count <= 32 else { throw RunError.io }
            let output = try session.respond(frame).encoded()
            try output.withUnsafeBytes { raw in
                var sent = 0
                while sent < raw.count {
                    let amount = write(fd,raw.baseAddress!.advanced(by:sent),raw.count-sent)
                    if amount < 0 && errno == EINTR { continue }
                    guard amount > 0 else { throw RunError.io }
                    sent += amount
                }
            }
            // Never log payloads, credentials or identifiers supplied by guest.
            print("orange-host: replied method=\(frame.method) request=\(frame.request)")
            fflush(stdout)
        }
    }
}

final class CompanionMenu: NSObject, NSMenuDelegate, CBCentralManagerDelegate {
    let consent: AudioConsent
    let brightness: BrightnessConsent
    let wifi: RadioConsent
    let bluetooth: RadioConsent
    let clipboard: ClipboardShare
    let clipboardItem = NSMenuItem(title: "Share the clipboard with OrangeOS (text)", action: #selector(toggleClipboard), keyEquivalent: "")
    let wifiItem = NSMenuItem(title: "Allow OrangeOS to turn Wi-Fi on and off", action: #selector(toggleWiFi), keyEquivalent: "")
    let bluetoothPowerItem = NSMenuItem(title: "Allow OrangeOS to turn Bluetooth on and off", action: #selector(toggleBluetoothPower), keyEquivalent: "")
    let item: NSStatusItem
    let grantItem = NSMenuItem(title: "Allow OrangeOS to change Mac volume", action: #selector(toggleAudio), keyEquivalent: "")
    let brightnessItem = NSMenuItem(title: "Allow built-in display brightness control", action: #selector(toggleBrightness), keyEquivalent: "")
    let bluetoothItem = NSMenuItem(title: "", action: #selector(bluetoothPermission), keyEquivalent: "")
    /// Created when the person chooses the Bluetooth item, or at start when
    /// Bluetooth was granted on the command line: creating a manager is what
    /// makes macOS ask. It never scans or connects.
    var bluetoothManager: CBCentralManager?
    init(consent: AudioConsent, brightness: BrightnessConsent, wifi: RadioConsent, bluetooth: RadioConsent, clipboard: ClipboardShare) {
        self.consent = consent
        self.brightness = brightness
        self.wifi = wifi
        self.bluetooth = bluetooth
        self.clipboard = clipboard
        item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        super.init()
        item.button?.image = NSImage(systemSymbolName: "speaker.wave.2", accessibilityDescription: "OrangeOS Companion")
        let menu = NSMenu()
        let title = NSMenuItem(title: "OrangeOS Companion", action: nil, keyEquivalent: "")
        title.isEnabled = false; menu.addItem(title)
        let scope = NSMenuItem(title: "These controls affect this Mac", action: nil, keyEquivalent: "")
        scope.isEnabled = false; menu.addItem(scope)
        menu.addItem(.separator())
        grantItem.target = self; menu.addItem(grantItem)
        brightnessItem.target = self; menu.addItem(brightnessItem)
        wifiItem.target = self; menu.addItem(wifiItem)
        bluetoothPowerItem.target = self; menu.addItem(bluetoothPowerItem)
        clipboardItem.target = self; menu.addItem(clipboardItem)
        bluetoothItem.target = self; menu.addItem(bluetoothItem)
        // Grants given when the companion was started show as ticked.
        grantItem.state = consent.allowed ? .on : .off
        brightnessItem.state = brightness.allowed ? .on : .off
        wifiItem.state = wifi.allowed ? .on : .off
        bluetoothPowerItem.state = bluetooth.allowed ? .on : .off
        clipboardItem.state = clipboard.allowed ? .on : .off
        let compatibility = NSMenuItem(title: "Display uses a macOS compatibility adapter", action: nil, keyEquivalent: "")
        compatibility.isEnabled = false; menu.addItem(compatibility)
        menu.addItem(.separator())
        let quit = NSMenuItem(title: "Disconnect and quit", action: #selector(disconnect), keyEquivalent: "")
        quit.target = self; menu.addItem(quit)
        menu.delegate = self
        item.menu = menu
        refreshBluetooth()
        // Started with Bluetooth already granted (scripts/run-desktop.sh does
        // this): the person has asked for real Bluetooth, so let macOS put
        // its own question now instead of waiting for the menu item. macOS
        // asks once and remembers the answer; a denial is never asked again.
        // Only from the app bundle: without its Info.plist text macOS stops a
        // program that asks.
        if bluetooth.allowed && CBManager.authorization == .notDetermined,
           Bundle.main.object(forInfoDictionaryKey: "NSBluetoothAlwaysUsageDescription") != nil { bluetoothPermission() }
    }
    func menuWillOpen(_ menu: NSMenu) { refreshBluetooth() }
    func centralManagerDidUpdateState(_ central: CBCentralManager) { refreshBluetooth() }
    func refreshBluetooth() {
        switch CBManager.authorization {
        case .allowedAlways:
            bluetoothItem.title = "Bluetooth status shared (on/off, connected count)"
            bluetoothItem.state = .on
        case .denied, .restricted:
            bluetoothItem.title = "Bluetooth status: allow in System Settings…"
            bluetoothItem.state = .off
        default:
            bluetoothItem.title = "Show Mac Bluetooth status in OrangeOS…"
            bluetoothItem.state = .off
        }
    }
    @objc func bluetoothPermission() {
        switch CBManager.authorization {
        case .notDetermined:
            if bluetoothManager == nil { bluetoothManager = CBCentralManager(delegate: self, queue: nil) }
        default:
            // Granting after a denial, and revoking, belong to macOS.
            if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Bluetooth") {
                NSWorkspace.shared.open(url)
            }
        }
    }
    @objc func toggleAudio() {
        consent.setAllowed(!consent.allowed)
        grantItem.state = consent.allowed ? .on : .off
    }
    @objc func toggleBrightness() {
        brightness.setAllowed(!brightness.allowed)
        brightnessItem.state = brightness.allowed ? .on : .off
    }
    @objc func toggleWiFi() {
        wifi.setAllowed(!wifi.allowed)
        wifiItem.state = wifi.allowed ? .on : .off
    }
    @objc func toggleBluetoothPower() {
        bluetooth.setAllowed(!bluetooth.allowed)
        bluetoothPowerItem.state = bluetooth.allowed ? .on : .off
    }
    @objc func toggleClipboard() {
        clipboard.setAllowed(!clipboard.allowed)
        clipboardItem.state = clipboard.allowed ? .on : .off
    }
    @objc func disconnect() {
        clipboard.setAllowed(false); consent.setAllowed(false); brightness.setAllowed(false); wifi.setAllowed(false); bluetooth.setAllowed(false)
        NSApplication.shared.terminate(nil)
    }
}

func runConnections(path: String, token: Data, monitor: HardwareMonitor, consent: AudioConsent?, brightness: BrightnessConsent?, wifi: RadioConsent?, bluetooth: RadioConsent?, clipboard: ClipboardShare?) throws {
    while true {
        let fd: Int32
        do { fd = try connectSocket(path) }
        catch RunError.connection { Thread.sleep(forTimeInterval:0.25); continue }
        do { try serve(fd,token:token,monitor:monitor,consent:consent,brightness:brightness,wifi:wifi,bluetooth:bluetooth,clipboard:clipboard) }
        catch { fputs("orange-host: rejected session or transport failure\n",stderr) }
        close(fd)
        Thread.sleep(forTimeInterval:0.25)
    }
}

/// macOS attributes a privacy prompt to the "responsible" process, which for a
/// program started from a terminal or a script is that terminal, not this
/// companion. The menu-bar companion therefore runs itself again as its own
/// responsible process, so the Bluetooth prompt names OrangeOS Companion and
/// uses its Info.plist purpose string. The first process only waits and
/// forwards termination. Without the (private, long-stable) spawn attribute
/// the companion simply runs as before.
var disclaimedChild: pid_t = 0
func runDisclaimed(_ args: [String]) -> Int32? {
    guard getenv("ORANGE_COMPANION_DISCLAIMED") == nil, let executable = Bundle.main.executablePath,
          let symbol = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "responsibility_spawnattrs_setdisclaim") else { return nil }
    typealias Disclaim = @convention(c) (UnsafeMutablePointer<posix_spawnattr_t?>, Int32) -> Int32
    var attributes: posix_spawnattr_t? = nil
    guard posix_spawnattr_init(&attributes) == 0 else { return nil }
    defer { posix_spawnattr_destroy(&attributes) }
    guard unsafeBitCast(symbol, to: Disclaim.self)(&attributes, 1) == 0 else { return nil }
    setenv("ORANGE_COMPANION_DISCLAIMED", "1", 1)
    let argv: [UnsafeMutablePointer<CChar>?] = args.map { strdup($0) } + [nil]
    defer { argv.forEach { free($0) } }
    guard posix_spawn(&disclaimedChild, executable, nil, &attributes, argv, environ) == 0 else {
        unsetenv("ORANGE_COMPANION_DISCLAIMED")
        return nil
    }
    for sig in [SIGTERM, SIGINT, SIGHUP] { signal(sig) { received in kill(disclaimedChild, received) } }
    var status: Int32 = 0
    while waitpid(disclaimedChild, &status, 0) == -1 && errno == EINTR {}
    return (status & 0x7f) == 0 ? (status >> 8) & 0xff : 128 + (status & 0x7f)
}

do {
    let args = CommandLine.arguments
    if args.count == 2 && args[1] == "--verify-brightness-write" {
        let result = BuiltinDisplay.verifyUnchangedWrite()
        print("Built-in brightness unchanged-level write/readback: \(result)")
        exit(result == "applied" ? 0 : 1)
    }
    if args.count == 2 && args[1] == "--verify-audio-write" {
        let result = AudioPower.verifyUnchangedVolumeWrite()
        print("CoreAudio unchanged-level write/readback: \(result)")
        exit(result == "applied" ? 0 : 1)
    }
    if args.count == 2 && args[1] == "--verify-wifi-write" {
        let result = Radios.verifyUnchangedWiFi()
        print("Wi-Fi unchanged-state write/readback: \(result)")
        exit(result == "applied" ? 0 : 1)
    }
    if args.count == 2 && args[1] == "--verify-bluetooth-write" {
        let result = Radios.verifyUnchangedBluetooth()
        print("Bluetooth unchanged-state write/readback: \(result)")
        exit(result == "applied" ? 0 : 1)
    }
    if args.count == 2 && args[1] == "--probe-hardware" {
        let monitor = HardwareMonitor()
        let deadline = Date().addingTimeInterval(5)
        while monitor.current().freshness == "unavailable" && Date() < deadline { Thread.sleep(forTimeInterval: 0.05) }
        let encoder = JSONEncoder(); encoder.outputFormatting = [.sortedKeys, .prettyPrinted]
        print(String(decoding: try encoder.encode(monitor.current()), as: UTF8.self))
        exit(0)
    }
    // --controls shows the menu with a grant for each control; --grant a,b
    // starts with those grants already given (the person who starts the
    // companion chooses; each stays visible and can be switched off).
    let controls = args.count >= 6 && args[5] == "--controls"
    let granted: Set<String> = args.count == 8 && args[6] == "--grant" ? Set(args[7].split(separator: ",").map(String.init)) : []
    guard args.count == 5 || (controls && (args.count == 6 || args.count == 8)), args[1] == "--socket", args[3] == "--token-file",
          granted.isSubset(of: ["sound", "brightness", "wifi", "bluetooth", "clipboard"]), args.count != 8 || args[6] == "--grant" else { throw RunError.arguments }
    let token = try readToken(args[4])
    _ = try Session(token: token)
    if controls, let status = runDisclaimed(args) { exit(status) }
    let consent = AudioConsent()
    let brightness = BrightnessConsent()
    let wifi = RadioConsent(.wifi)
    let bluetooth = RadioConsent(.bluetooth)
    consent.setAllowed(granted.contains("sound"))
    brightness.setAllowed(granted.contains("brightness"))
    wifi.setAllowed(granted.contains("wifi"))
    bluetooth.setAllowed(granted.contains("bluetooth"))
    let clipboard = ClipboardShare()
    clipboard.setAllowed(granted.contains("clipboard"))
    let monitor = HardwareMonitor(audioConsent: consent, brightnessConsent: brightness, wifiConsent: wifi, bluetoothConsent: bluetooth)
    print(controls ? "orange-host: controls need grants in the Mac menu bar; granted at start: \(granted.sorted().joined(separator: ","))" : "orange-host: read-only companion; host mutations disabled")
    fflush(stdout)
    if controls {
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        let menu = CompanionMenu(consent: consent, brightness: brightness, wifi: wifi, bluetooth: bluetooth, clipboard: clipboard)
        Thread.detachNewThread {
            do { try runConnections(path: args[2], token: token, monitor: monitor, consent: consent, brightness: brightness, wifi: wifi, bluetooth: bluetooth, clipboard: clipboard) }
            catch { fputs("orange-host: unsafe session path\n", stderr); exit(1) }
        }
        withExtendedLifetime(menu) { app.run() }
    } else {
        try runConnections(path: args[2], token: token, monitor: monitor, consent: nil, brightness: nil, wifi: nil, bluetooth: nil, clipboard: nil)
    }
} catch {
    fputs("orange-host: invalid arguments or unsafe session files\n",stderr)
    exit(1)
}
