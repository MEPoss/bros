import Foundation
import JavaScriptCore
import XCTest
@testable import Search

/// `requestIdleCallback` for scripts an extension runs in a page's own world:
/// put before those that name it, and no others.
@available(macOS 15.4, *)
final class ExtensionIdleTests: XCTestCase {
    private func prepared(_ body: String, world: String) throws -> (URL, () throws -> [String]) {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("search-idle-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: folder) }
        let manifest: [String: Any] = [
            "manifest_version": 3, "name": "Idle", "version": "1",
            "content_scripts": [["matches": ["https://*/*"], "js": ["page.js"], "world": world]],
        ]
        try JSONSerialization.data(withJSONObject: manifest).write(to: folder.appendingPathComponent("manifest.json"))
        try body.write(to: folder.appendingPathComponent("page.js"), atomically: true, encoding: .utf8)
        return (folder, {
            let data = try Data(contentsOf: folder.appendingPathComponent("manifest.json"))
            let read = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
            return (read["content_scripts"] as? [[String: Any]] ?? []).flatMap { $0["js"] as? [String] ?? [] }
        })
    }

    func testOnlyAPageScriptThatNamesItGetsIt() throws {
        let (folder, scripts) = try prepared("requestIdleCallback(() => {})", world: "MAIN")
        try ExtensionShims.prepare(folder)
        XCTAssertEqual(try scripts(), [ExtensionShims.passkeys, ExtensionShims.idle, "page.js"])
        XCTAssertTrue(FileManager.default.fileExists(atPath: folder.appendingPathComponent(ExtensionShims.idle).path))
        // Prepared again, as after an update of Search: one copy still.
        try ExtensionShims.prepare(folder, workerGeneration: 1)
        XCTAssertEqual(try scripts(), [ExtensionShims.passkeys, ExtensionShims.idle, "page.js"])

        let (plain, without) = try prepared("setTimeout(() => {})", world: "MAIN")
        try ExtensionShims.prepare(plain)
        XCTAssertEqual(try without(), [ExtensionShims.passkeys, "page.js"])

        let (isolated, own) = try prepared("requestIdleCallback(() => {})", world: "ISOLATED")
        try ExtensionShims.prepare(isolated)
        XCTAssertEqual(try own(), [ExtensionShims.contentFile, "page.js"])
    }

    func testItRunsOnceAndCanBeCancelledAndLeavesWebKitsAlone() throws {
        let context = try XCTUnwrap(JSContext())
        context.evaluateScript("""
        var window = this, timers = new Map(), next = 0;
        function setTimeout(f) { timers.set(++next, f); return next; }
        function clearTimeout(id) { timers.delete(id); }
        """)
        context.evaluateScript(ExtensionShims.idlePage)
        context.evaluateScript("""
        var ran = [];
        requestIdleCallback(d => ran.push(d.didTimeout, d.timeRemaining() > 0));
        cancelIdleCallback(requestIdleCallback(() => ran.push("cancelled")));
        timers.forEach(f => f());
        """)
        XCTAssertNil(context.exception)
        XCTAssertEqual(context.evaluateScript("JSON.stringify(ran)").toString(), "[false,true]")
        context.evaluateScript("var mine = requestIdleCallback")
        context.evaluateScript(ExtensionShims.idlePage)
        XCTAssertTrue(context.evaluateScript("requestIdleCallback === mine").toBool())
    }
}
