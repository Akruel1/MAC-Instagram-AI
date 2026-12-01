import XCTest
@testable import DesignSystem
@testable import AppUI
@testable import BackendInterface

final class ChatMarkdownAndComposerTests: XCTestCase {
    func testParsesHeadingsBoldItalicAndLists() {
        let md = """
        # Title
        ## Sub
        ### Section
        This has **bold** and *italic* text.
        - one
        - two
        1. first
        2. second
        """
        let doc = MarkdownDocument.parse(md)
        XCTAssertEqual(doc.blocks.count, 6)
        guard case .heading(1, "Title") = doc.blocks[0] else { return XCTFail("h1") }
        guard case .heading(2, "Sub") = doc.blocks[1] else { return XCTFail("h2") }
        guard case .heading(3, "Section") = doc.blocks[2] else { return XCTFail("h3") }
        guard case .paragraph(let p) = doc.blocks[3] else { return XCTFail("paragraph") }
        XCTAssertTrue(p.contains("**bold**"))
        guard case .bulletedList(let bullets) = doc.blocks[4] else { return XCTFail("bullets") }
        XCTAssertEqual(bullets, ["one", "two"])
        guard case .numberedList(let nums) = doc.blocks[5] else { return XCTFail("nums") }
        XCTAssertEqual(nums, ["first", "second"])
    }

    func testParsesCodeBlocksInlineFenceAndQuotes() {
        let md = """
        Use `code` inline.
        ```swift
        let x = 1
        ```
        > quoted
        ---
        """
        let doc = MarkdownDocument.parse(md)
        XCTAssertTrue(doc.blocks.contains(where: {
            if case .paragraph = $0 { return true }
            return false
        }))
        guard let code = doc.blocks.first(where: {
            if case .codeBlock = $0 { return true }
            return false
        }), case .codeBlock(let lang, let body) = code else {
            return XCTFail("code block")
        }
        XCTAssertEqual(lang, "swift")
        XCTAssertEqual(body, "let x = 1")
        XCTAssertTrue(doc.blocks.contains(where: {
            if case .blockQuote(let lines) = $0 { return lines == ["quoted"] }
            return false
        }))
        XCTAssertTrue(doc.blocks.contains(where: {
            if case .thematicBreak = $0 { return true }
            return false
        }))
    }

    func testParsesGFMTablesWithoutRawPipes() {
        let md = """
        | Metric | Value | Note |
        | --- | ---: | :--- |
        | reach | 12 | [ok](https://example.com) |
        | likes | 0 | actual zero |
        """
        let doc = MarkdownDocument.parse(md)
        guard case .table(let headers, let alignments, let rows) = doc.blocks.first else {
            return XCTFail("expected table block, got \(doc.blocks)")
        }
        XCTAssertEqual(headers, ["Metric", "Value", "Note"])
        XCTAssertEqual(alignments, [.left, .right, .left])
        XCTAssertEqual(rows.count, 2)
        XCTAssertEqual(rows[0][0], "reach")
        XCTAssertTrue(rows[0][2].contains("https://example.com"))
        let rendered = String(describing: doc.blocks)
        XCTAssertFalse(rendered.contains("| ---"))
    }

    func testParsesHeadingLevelsThroughH6() {
        let md = """
        # H1
        ## H2
        ### H3
        #### H4
        ##### H5
        ###### H6
        """
        let doc = MarkdownDocument.parse(md)
        XCTAssertEqual(doc.blocks.count, 6)
        for level in 1...6 {
            guard case .heading(let parsed, _) = doc.blocks[level - 1] else {
                return XCTFail("heading \(level)")
            }
            XCTAssertEqual(parsed, level)
        }
    }

    func testMultilineParagraphPreserved() {
        let doc = MarkdownDocument.parse("line one\nline two\n\n# Next")
        guard case .paragraph(let p) = doc.blocks.first else { return XCTFail("paragraph") }
        XCTAssertEqual(p, "line one\nline two")
        guard case .heading(1, "Next") = doc.blocks.last else { return XCTFail("heading") }
    }

    func testSanitizeStripsHTMLAndScripts() {
        let raw = "<script>alert(1)</script>Hello <b>world</b> [ok](https://example.com)"
        let cleaned = MarkdownDocument.sanitize(raw)
        XCTAssertFalse(cleaned.localizedCaseInsensitiveContains("<script"))
        XCTAssertFalse(cleaned.contains("<b>"))
        XCTAssertTrue(cleaned.contains("Hello"))
        XCTAssertTrue(cleaned.contains("https://example.com"))
    }

    func testSafeURLAllowsOnlyHTTPSchemes() {
        XCTAssertTrue(MarkdownView.isSafeURL(URL(string: "https://example.com")!))
        XCTAssertTrue(MarkdownView.isSafeURL(URL(string: "http://example.com")!))
        XCTAssertFalse(MarkdownView.isSafeURL(URL(string: "javascript:alert(1)")!))
        XCTAssertFalse(MarkdownView.isSafeURL(URL(string: "file:///tmp/x")!))
    }

    func testEnterSubmitsWhenDraftNonEmpty() {
        let action = ChatComposerKeyPolicy.action(
            key: .return,
            modifiers: [],
            draft: "hello",
            isBusy: false,
            isComposing: false
        )
        XCTAssertEqual(action, .send)
    }

    func testShiftEnterInsertsNewline() {
        let action = ChatComposerKeyPolicy.action(
            key: .return,
            modifiers: [.shift],
            draft: "hello",
            isBusy: false,
            isComposing: false
        )
        XCTAssertEqual(action, .insertNewline)
    }

    func testCmdEnterSubmits() {
        let action = ChatComposerKeyPolicy.action(
            key: .return,
            modifiers: [.command],
            draft: "hello",
            isBusy: false,
            isComposing: false
        )
        XCTAssertEqual(action, .send)
    }

    func testEmptyAndWhitespaceDraftNotSubmitted() {
        XCTAssertEqual(
            ChatComposerKeyPolicy.action(key: .return, modifiers: [], draft: "   \n", isBusy: false, isComposing: false),
            .ignore
        )
        XCTAssertFalse(ChatComposerKeyPolicy.canSubmit(draft: "  ", isBusy: false, isComposing: false))
    }

    func testIMECompositionIgnoresSubmitKeys() {
        let action = ChatComposerKeyPolicy.action(
            key: .return,
            modifiers: [],
            draft: "こんにちは",
            isBusy: false,
            isComposing: true
        )
        XCTAssertEqual(action, .ignore)
    }

    func testBusyBlocksResubmit() {
        XCTAssertEqual(
            ChatComposerKeyPolicy.action(key: .return, modifiers: [.command], draft: "x", isBusy: true, isComposing: false),
            .ignore
        )
        XCTAssertFalse(ChatComposerKeyPolicy.canSubmit(draft: "x", isBusy: true, isComposing: false))
    }

    func testEscapeDoesNotSend() {
        XCTAssertEqual(
            ChatComposerKeyPolicy.action(key: .escape, modifiers: [], draft: "x", isBusy: false, isComposing: false),
            .ignore
        )
    }

    func testEmptyAssistantBubblesFilteredAndToolRowsShown() {
        let messages = [
            ChatMessageDTO(id: "1", conversationId: "c", role: "user", text: "hi", createdAt: Date()),
            ChatMessageDTO(
                id: "2",
                conversationId: "c",
                role: "assistant",
                text: "",
                createdAt: Date(),
                toolSummary: "Used tool: get_instagram_analytics"
            ),
            ChatMessageDTO(
                id: "3",
                conversationId: "c",
                role: "tool",
                text: "",
                createdAt: Date(),
                toolSummary: "Tool result: {\"ok\":true}"
            ),
            ChatMessageDTO(id: "4", conversationId: "c", role: "assistant", text: "  ", createdAt: Date()),
            ChatMessageDTO(id: "5", conversationId: "c", role: "assistant", text: "# Done", createdAt: Date())
        ]
        let rows = ChatMessagePresentation.rows(from: messages)
        XCTAssertEqual(rows.map(\.kind), [.user, .toolActivity, .toolResult, .assistant])
        XCTAssertEqual(rows.last?.text, "# Done")
        XCTAssertFalse(rows.contains(where: { $0.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }))
    }

    func testShouldPersistAssistantContentRules() {
        XCTAssertFalse(ChatMessagePresentation.shouldPersistAssistantContent(text: "  ", hasToolUses: false))
        XCTAssertTrue(ChatMessagePresentation.shouldPersistAssistantContent(text: "  ", hasToolUses: true))
        XCTAssertTrue(ChatMessagePresentation.shouldPersistAssistantContent(text: "hi", hasToolUses: false))
    }

    func testStreamingEmptyChunksDoNotCreateVisibleRows() {
        let emptyChunks = [
            ChatMessageDTO(id: "a", conversationId: "c", role: "assistant", text: "", createdAt: Date()),
            ChatMessageDTO(id: "b", conversationId: "c", role: "assistant", text: "\n\n", createdAt: Date())
        ]
        XCTAssertTrue(ChatMessagePresentation.rows(from: emptyChunks).isEmpty)
    }
}
