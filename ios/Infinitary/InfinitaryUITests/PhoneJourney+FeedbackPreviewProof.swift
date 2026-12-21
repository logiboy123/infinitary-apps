import XCTest

extension PhoneJourney {
    func testFeedbackPreviewNativeProof() async throws {
        try await launchJoined()
        let fixture = try await home("feedback-preview-proof")
        let title = try XCTUnwrap(fixture["title"] as? String)
        XCTAssertTrue(cardHeading(title).waitForPresence(timeout: 20), app.debugDescription)
        waitForShownBodyRevealed()

        let card = app.scrollViews["card-scroll"].firstMatch
        let body = app.webViews.matching(identifier: "card-body").firstMatch
        let finalParagraph = "The stale check count corrected itself only after I closed and reopened the card."
        let destination = "POST /repos/infinitary-labs/infinitary-apps/issues"

        func text(_ words: String) -> XCUIElementQuery {
            body.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", words))
        }
        func onCard(_ words: String) -> XCUIElement? {
            text(words).allElementsBoundByIndex.filter { node in
                guard node.isHittable, !node.frame.isEmpty else { return false }
                let middle = CGPoint(x: node.frame.midX, y: node.frame.midY)
                return card.frame.contains(middle)
                    && node.frame.height < card.frame.height * 0.6
            }.min { $0.frame.height < $1.frame.height }
        }
        func moveCard(towardEnd: Bool) {
            let start = card.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: towardEnd ? 0.72 : 0.30))
            let end = card.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: towardEnd ? 0.30 : 0.72))
            start.press(forDuration: 0.05, thenDragTo: end, withVelocity: .slow, thenHoldForDuration: 0.2)
        }
        func verifyUnsent(_ stage: String) async throws {
            let reading = try await home("feedback-preview-proof", method: "GET")
            XCTAssertEqual(reading["kept"] as? Bool, true, stage)
            XCTAssertEqual(reading["sent"] as? Bool, false, stage)
            XCTAssertEqual(reading["approvalActions"] as? Int, 0, stage)
            XCTAssertEqual(reading["cardOpen"] as? Bool, true, stage)
            XCTAssertEqual(reading["publishAvailable"] as? Bool, true, stage)
            print("Feedback preview \(stage): kept=true sent=false approvalActions=0 cardOpen=true publishAvailable=true")
        }
        func reveal(_ words: String, towardEnd: Bool) throws -> XCUIElement {
            for step in 0...12 {
                if let node = onCard(words) { return node }
                if step < 12 { moveCard(towardEnd: towardEnd) }
            }
            return try XCTUnwrap(onCard(words), "Did not reach \(words) in the card viewport")
        }

        let open = try reveal("Read the rest", towardEnd: true)
        let openHeight = open.frame.midY
        XCTAssertNotNil(onCard("Includes diagnostics"))
        XCTAssertFalse(text(finalParagraph).firstMatch.exists)
        try await verifyUnsent("before the opening tap")
        picture("feedback-01-closed")
        tapOnPhone(open)

        XCTAssertTrue(text("Show less").firstMatch.waitForPresence(timeout: 10), app.debugDescription)
        let expanded = try XCTUnwrap(onCard("Show less"), "The divider moved off screen when opened")
        XCTAssertEqual(expanded.frame.midY, openHeight, accuracy: 36)
        XCTAssertNotNil(onCard("Includes diagnostics"))
        XCTAssertTrue(text(finalParagraph).firstMatch.exists, "The continuation is present; a still must prove its visibility after scrolling")
        try await verifyUnsent("after the opening tap")
        picture("feedback-02-at-divider")

        var reachedEnd = false
        var sawFinalParagraph = false
        for step in 1...12 {
            moveCard(towardEnd: true)
            if onCard(finalParagraph) != nil { sawFinalParagraph = true }
            picture("feedback-03-scroll-\(step)")
            if onCard(destination) != nil {
                reachedEnd = true
                print("Feedback preview reached the request line after \(step) native card swipes")
                break
            }
        }
        XCTAssertTrue(sawFinalParagraph, "The final paragraph must enter the card viewport")
        XCTAssertTrue(reachedEnd, "Only card swipes should bring the draft ending into view")
        try await verifyUnsent("after scrolling to the end")

        let close = try reveal("Show less", towardEnd: false)
        tapOnPhone(close)
        XCTAssertTrue(text("Read the rest").firstMatch.waitForPresence(timeout: 10), app.debugDescription)
        XCTAssertNotNil(onCard("Read the rest"))
        XCTAssertFalse(text(finalParagraph).firstMatch.exists)
        try await verifyUnsent("after the closing tap")
        picture("feedback-04-closed-again")
    }
}
