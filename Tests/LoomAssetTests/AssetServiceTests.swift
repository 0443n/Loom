import Foundation
import LoomAssetServer
import LoomAssetWire
import XCTest

final class AssetServiceTests: XCTestCase {
    func testServiceRefusesToAnswerOutsideItsSandboxedConnection() {
        var replies = 0
        LoomAssetService().prepare(Data("{}".utf8), operation: LoomAssetServiceInterface.Operation.json.rawValue) { status, payload, files in
            replies += 1
            XCTAssertEqual(status, LoomAssetServiceInterface.Status.unavailable.rawValue)
            XCTAssertNil(payload)
            XCTAssertNil(files)
        }
        XCTAssertEqual(replies, 1)
    }

    func testServerModuleStillExposesTheParsers() throws {
        XCTAssertEqual(try LoomAssetJSONParser.parse(Data("[1]".utf8), limits: .json, requiresRecord: false), .list([.int(1)]))
    }
}
