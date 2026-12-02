import CoreGraphics
import Foundation
import SwiftData
import Testing
@testable import LanguageApe

/// Word frames left over from a previous page must never select a space (or anything) on the
/// current page.
struct StaleFrameTests {
    @Test func framesFromAnotherPageAreIgnored() {
        let store = FrameStore()
        let current = UUID(), old = UUID()
        store.reset(for: current)
        store.record(CGRect(x: 0, y: 0, width: 10, height: 10), for: 3, page: old)
        #expect(store.frames.isEmpty)
        store.record(CGRect(x: 0, y: 0, width: 10, height: 10), for: 3, page: current)
        #expect(store.frames[3] != nil)
        store.reset(for: old)
        #expect(store.frames.isEmpty)
    }

    @Test func eachPageHasItsOwnID() {
        #expect(ReaderPage(paragraphs: ["Een."]).id != ReaderPage(paragraphs: ["Een."]).id)
    }

    @Test func aStaleFrameOnASpaceCannotBeSelected() throws {
        let page = ReaderPage(paragraphs: ["De kat slaapt."])
        let space = try #require(page.tokens.indices.first { page.tokens[$0].text == " " })
        var model = SelectionModel(page: page)
        // Only a (stale) frame for the space sits under the tap.
        let tapped = model.tap(at: CGPoint(x: 5, y: 5), frames: [space: CGRect(x: 0, y: 0, width: 10, height: 10)])
        #expect(!tapped)
        #expect(model.selection == nil)
    }

    @Test func aStaleFrameBeyondThePageIsIgnored() {
        let page = ReaderPage(paragraphs: ["Kort."])
        var model = SelectionModel(page: page)
        let tapped = model.tap(at: CGPoint(x: 5, y: 5), frames: [999: CGRect(x: 0, y: 0, width: 10, height: 10)])
        #expect(!tapped)
        model.beginDrag(at: CGPoint(x: 5, y: 5), frames: [999: CGRect(x: 0, y: 0, width: 10, height: 10)])
        #expect(model.selection == nil)
    }

    @Test func turningThePageStartsWithNoFrames() throws {
        let container = try ModelContainer.languageApe(inMemory: true)
        let story = Story(title: "Twee")
        container.mainContext.insert(story)
        story.appendPage(text: "Eerste pagina met woorden.", imageData: nil)
        story.appendPage(text: "Tweede.", imageData: nil)
        let model = ReaderModel(story: story, translator: FakeTranslator())
        model.rebuildPage()
        let firstID = try #require(model.page?.id)
        model.frames.record(CGRect(x: 0, y: 0, width: 10, height: 10), for: 4, page: firstID)
        #expect(!model.frames.frames.isEmpty)

        model.pageIndex = 1
        model.rebuildPage()
        #expect(model.frames.frames.isEmpty)
        // A late report from the first page's views is dropped.
        model.frames.record(CGRect(x: 0, y: 0, width: 10, height: 10), for: 4, page: firstID)
        #expect(model.frames.frames.isEmpty)
        #expect(model.frames.pageID == model.page?.id)
    }
}
