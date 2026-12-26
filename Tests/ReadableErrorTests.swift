import Foundation
import Testing

struct ReadableErrorTests {
    @Test func posixErrorIsExplained() {
        #expect(POSIXError(.ENOENT).readableMessage == "This folder or file no longer exists.")
        #expect(POSIXError(.EPERM).readableMessage.contains("Full Disk Access"))
    }

    @Test func causeInsideCocoaErrorIsUsed() {
        let error = CocoaError(.fileWriteNoPermission, userInfo: [NSUnderlyingErrorKey: POSIXError(.EACCES) as NSError])
        #expect(error.readableMessage.contains("Full Disk Access"))
    }

    @Test func otherErrorsKeepSystemText() {
        let error = NSError(domain: "test", code: 1, userInfo: [NSLocalizedDescriptionKey: "Text"])
        #expect(error.readableMessage == "Text")
    }
}
