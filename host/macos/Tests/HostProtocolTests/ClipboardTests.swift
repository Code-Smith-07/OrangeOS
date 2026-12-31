import AppKit
import XCTest
@testable import HostHardware
@testable import HostProtocol

/// All on a pasteboard of the test's own: the person's clipboard is never
/// read or changed.
final class ClipboardTests: XCTestCase {
    let token = Data(String(repeating: "a", count: 64).utf8)
    var board: NSPasteboard!
    override func setUp() { board = NSPasteboard(name: NSPasteboard.Name("orangeos-test-\(UUID().uuidString)")) }
    override func tearDown() { board.releaseGlobally() }

    func put(_ text: String, marking type: String? = nil) {
        board.clearContents()
        board.setString(text, forType: .string)
        if let type { board.setData(Data(), forType: NSPasteboard.PasteboardType(type)) }
    }
    func words(_ values: [UInt32]) -> Data {
        var data = Data()
        for v in values { for i in 0..<4 { data.append(UInt8(truncatingIfNeeded: v >> (i*8))) } }
        return data
    }

    func testNothingWithoutPermission() {
        put("hello")
        let share = ClipboardShare(pasteboard: board)
        XCTAssertNil(share.read(known: 0, offset: 0))
        XCTAssertEqual(share.write(total: 2, offset: 0, bytes: Data("no".utf8)), "permission_denied")
        XCTAssertEqual(board.string(forType: .string), "hello")
        share.setAllowed(true)
        XCTAssertEqual(share.read(known: 0, offset: 0)?.bytes, Data("hello".utf8))
        share.setAllowed(false)
        XCTAssertNil(share.read(known: 0, offset: 0))
    }
    func testLongTextInPiecesAndNoRepeat() {
        let text = String(repeating: "Größe, 大きさ. ", count: 1000)
        put(text)
        let share = ClipboardShare(pasteboard: board)
        share.setAllowed(true)
        var got = Data(), change: UInt32 = 0
        repeat {
            let part = share.read(known: 0, offset: UInt32(got.count))!
            XCTAssertLessThanOrEqual(part.bytes.count, 4000)
            change = part.change
            got += part.bytes
            if got.count == Int(part.total) { break }
        } while true
        XCTAssertEqual(String(decoding: got, as: UTF8.self), text)
        XCTAssertEqual(share.read(known: change, offset: 0)?.total, 0)
    }
    func testPasswordsAndPicturesStayOnTheMac() {
        let share = ClipboardShare(pasteboard: board)
        share.setAllowed(true)
        put("secret", marking: "org.nspasteboard.ConcealedType")
        XCTAssertEqual(share.read(known: 0, offset: 0)?.total, 0)
        put("passing", marking: "org.nspasteboard.TransientType")
        XCTAssertEqual(share.read(known: 0, offset: 0)?.total, 0)
        board.clearContents()
        board.setData(Data([1, 2, 3]), forType: .png)
        XCTAssertEqual(share.read(known: 0, offset: 0)?.total, 0)
    }
    func testTextFromOrangeOSDoesNotComeBack() {
        let share = ClipboardShare(pasteboard: board)
        share.setAllowed(true)
        XCTAssertEqual(share.write(total: 10, offset: 0, bytes: Data("hello".utf8)), "more")
        XCTAssertEqual(share.write(total: 10, offset: 7, bytes: Data("xx".utf8)), "out_of_order")
        XCTAssertEqual(share.write(total: 10, offset: 0, bytes: Data("hello".utf8)), "more")
        XCTAssertEqual(share.write(total: 10, offset: 5, bytes: Data("world".utf8)), "applied")
        XCTAssertEqual(board.string(forType: .string), "helloworld")
        XCTAssertEqual(share.read(known: 0, offset: 0)?.total, 0)
        put("from the Mac")
        XCTAssertEqual(share.read(known: 0, offset: 0)?.bytes, Data("from the Mac".utf8))
    }
    func testProtocolBoundsAndPermission() throws {
        var closed = try Session(token: token)
        _ = try closed.respond(Frame(method: 1, request: 1, payload: token))
        XCTAssertEqual(try closed.respond(Frame(method: 10, request: 2, payload: words([0, 0]))).flags, 2)
        XCTAssertEqual(try closed.respond(Frame(method: 11, request: 3, payload: words([1, 0]) + Data("x".utf8))).flags, 2)
        put("hi")
        let share = ClipboardShare(pasteboard: board)
        share.setAllowed(true)
        var open = try Session(token: token, clipboardRead: { share.read(known: $0, offset: $1) }, clipboardWrite: { share.write(total: $0, offset: $1, bytes: $2) })
        _ = try open.respond(Frame(method: 1, request: 1, payload: token))
        let reply = try open.respond(Frame(method: 10, request: 2, payload: words([0, 0])))
        XCTAssertEqual(reply.flags, 1)
        XCTAssertEqual(reply.payload.dropFirst(4), words([2]) + Data("hi".utf8))
        XCTAssertEqual(try open.respond(Frame(method: 10, request: 3, payload: words([0]))).flags, 2)
        XCTAssertEqual(try open.respond(Frame(method: 11, request: 4, payload: words([300_000, 0]))).flags, 2)
        XCTAssertEqual(try open.respond(Frame(method: 11, request: 5, payload: words([2, 0]) + Data("long".utf8))).flags, 2)
        XCTAssertEqual(try open.respond(Frame(method: 11, request: 6, payload: words([2, 0]) + Data("ok".utf8))).flags, 1)
        XCTAssertEqual(board.string(forType: .string), "ok")
    }
}
