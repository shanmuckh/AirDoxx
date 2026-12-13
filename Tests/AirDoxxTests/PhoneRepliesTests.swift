import XCTest
@testable import AirDoxx

final class PhoneRepliesTests: XCTestCase {
    private func b64(_ s: String) -> String { Data(s.utf8).base64EncodedString() }

    func testReadsHelperMessages() {
        XCTAssertEqual(ReplyMessage(line: "AD1 READY"), .ready)
        XCTAssertEqual(ReplyMessage(line: "AD1 CAN \(b64("0|app|1|a b:c|10")) 1700 \(b64("Ana 👋"))"),
                       .canReply(key: "0|app|1|a b:c|10", when: "1700", chat: "Ana 👋"))
        XCTAssertEqual(ReplyMessage(line: "AD1 CAN \(b64("k")) 1 -"), .canReply(key: "k", when: "1", chat: ""))
        XCTAssertEqual(ReplyMessage(line: "AD1 GONE \(b64("k"))"), .gone(key: "k"))
        XCTAssertEqual(ReplyMessage(line: "AD1 OK 7"), .sent(id: 7))
        XCTAssertEqual(ReplyMessage(line: "AD1 ERR 7 CHANGED"), .failed(id: 7, .chatChanged))
        XCTAssertEqual(ReplyMessage(line: "AD1 ERR 7 CanceledException"), .failed(id: 7, .refused))
    }

    func testIgnoresOtherOutput() {
        for line in ["", "WARNING: linker", "AD1", "AD1 CAN x", "AD1 OK seven", "AD1 GONE %%%"] {
            XCTAssertNil(ReplyMessage(line: line), line)
        }
    }

    func testCommandIsOneLineWhateverTheText() {
        let command = ReplyMessage.command(id: 3, target: ReplyTarget(key: "k", chat: ""), text: "a\nb $(x) 'q'")
        XCTAssertEqual(command, "REPLY 3 \(b64("k")) - \(b64("a\nb $(x) 'q'"))\n")
    }

    func testTargetNeedsTheSameNotificationAndTime() {
        var book = ReplyBook()
        book.add(key: "0|app|1|chat|10", when: "1700", chat: "Ana")
        XCTAssertEqual(book.target(key: "0|app|1|chat|10", when: "1700/1700"), ReplyTarget(key: "0|app|1|chat|10", chat: "Ana"))
        XCTAssertNil(book.target(key: "0|app|1|chat|10", when: "1699/1699"))
        XCTAssertNil(book.target(key: "0|app|1|other|10", when: "1700/1700"))
        book.remove(key: "0|app|1|chat|10")
        XCTAssertNil(book.target(key: "0|app|1|chat|10", when: "1700/1700"))
    }

    func testShortenedKeyMatchesOnlyWhenUnambiguous() {
        var book = ReplyBook()
        book.add(key: "0|app|1|tag\nA|10", when: "1700", chat: "Ana")
        XCTAssertEqual(book.target(key: "app|1|tag", when: "1700/1700")?.chat, "Ana")
        book.add(key: "0|app|1|tag\nB|10", when: "1700", chat: "Ben")
        XCTAssertNil(book.target(key: "app|1|tag", when: "1700/1700"))
    }

    func testOwnReplyIsHiddenOnceAndOnlyBriefly() {
        var n = NotificationBridge.PhoneNotification()
        n.key = "k"; n.text = "Ok"
        let now = Date()
        var own = NotificationBridge.OwnReplies()
        own.add("Ok ", key: "k", now: now)
        XCTAssertTrue(own.consume(n, now: now.addingTimeInterval(4)))
        XCTAssertFalse(own.consume(n, now: now.addingTimeInterval(8)), "the other person's own Ok must arrive")
        own.add("Ok", key: "k", now: now)
        XCTAssertFalse(own.consume(n, now: now.addingTimeInterval(31)))
        own.add("Ok", key: "other", now: now)
        n.key = "k2"
        XCTAssertFalse(own.consume(n, now: now))
    }

    func testSendingWithoutAPhoneReportsNotConnected() {
        let done = expectation(description: "answered")
        PhoneReplies().send("hi", to: ReplyTarget(key: "k", chat: "")) { failure in
            XCTAssertEqual(failure, .notConnected)
            done.fulfill()
        }
        wait(for: [done], timeout: 2)
    }
}
