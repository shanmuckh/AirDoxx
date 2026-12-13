import XCTest
@testable import AirDoxx

final class NotificationBridgeTests: XCTestCase {
    /// One record the way `dumpsys notification --noredact` prints it after the grep in poll().
    private func record(tag: String, when: Int, title: String, text: String, wrapped: Bool = false) -> String {
        let head = "    NotificationRecord(0x0a1b2c3d: pkg=com.instagram.android user=UserHandle{0} id=64278 tag=\(tag)"
        let tail = " importance=4 key=0|com.instagram.android|64278|\(tag)|10376: Notification(channel=direct shortcut=null))"
        return """
        \(wrapped ? head : head + tail)
              flags=SHOW_LIGHTS|AUTO_CANCEL
                    when=\(when)/\(when)
                        android.title=String (\(title))
                        android.text=String (\(text))
              mImportance=HIGH
        """
    }

    private let chatA = "1234567890;direct_v2:111111111111111"
    private let chatB = "1234567890;direct_v2:222222222222222"

    func testKeyKeepsEverythingAfterAColonInTheTag() {
        let parsed = NotificationBridge.parse(record(tag: chatA, when: 1, title: "Ana", text: "Hi"))
        XCTAssertEqual(parsed.map(\.key), ["0|com.instagram.android|64278|\(chatA)|10376"])
    }

    func testKeyKeepsSpacesInTheTag() {
        let parsed = NotificationBridge.parse(record(tag: "group chat", when: 1, title: "Ana", text: "Hi"))
        XCTAssertEqual(parsed.map(\.key), ["0|com.instagram.android|64278|group chat|10376"])
    }

    func testTwoUnchangedChatsAreReportedOnce() {
        let dump = record(tag: chatA, when: 1, title: "Ana", text: "Hi") + "\n"
            + record(tag: chatB, when: 2, title: "Ben", text: "Hello")
        let first = NotificationBridge.changes(in: NotificationBridge.parse(dump), since: [:])
        XCTAssertEqual(first.new.map(\.title), ["Ana", "Ben"])
        let second = NotificationBridge.changes(in: NotificationBridge.parse(dump), since: first.current)
        XCTAssertEqual(second.new.map(\.title), [])
    }

    /// Tags with a line break hide the key, so two notifications can still end up sharing one.
    func testNotificationsSharingAKeyAreReportedOnce() {
        let dump = record(tag: "chat", when: 1, title: "Ana", text: "Hi", wrapped: true) + "\n"
            + record(tag: "chat", when: 2, title: "Ben", text: "Hello", wrapped: true)
        let first = NotificationBridge.changes(in: NotificationBridge.parse(dump), since: [:])
        let second = NotificationBridge.changes(in: NotificationBridge.parse(dump), since: first.current)
        XCTAssertEqual(second.new.map(\.title), [])
    }

    func testANewMessageInAChatIsReported() {
        let before = NotificationBridge.changes(
            in: NotificationBridge.parse(record(tag: chatA, when: 1, title: "Ana", text: "Hi")), since: [:])
        let after = NotificationBridge.changes(
            in: NotificationBridge.parse(record(tag: chatA, when: 5, title: "Ana", text: "You there?")), since: before.current)
        XCTAssertEqual(after.new.map(\.text), ["You there?"])
    }
}
