import Testing
import Foundation
@testable import Vidrio

@MainActor
struct SettingsStoreTests {
    private func makeFileURL() -> URL {
        FileManager.default.temporaryDirectory
            .appendingPathComponent("vidrio-tests-\(UUID().uuidString)")
            .appendingPathComponent("settings.json")
    }

    @Test func testFreshStoreReturnsDefaults() {
        let store = SettingsStore(fileURL: makeFileURL())
        #expect(store.current == TerminalSettings.defaults)
    }

    @Test func testSavePersistsAcrossInstances() {
        let url = makeFileURL()
        let store = SettingsStore(fileURL: url)
        store.current.cols = 123
        store.save()

        let reopened = SettingsStore(fileURL: url)
        #expect(reopened.current.cols == 123)
    }

    @Test func testCorruptDataFallsBackToDefaults() throws {
        let url = makeFileURL()
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(),
                                                withIntermediateDirectories: true)
        try Data("not json".utf8).write(to: url)
        let store = SettingsStore(fileURL: url)
        #expect(store.current == TerminalSettings.defaults)
    }

    @Test func testSaveClampsBeforePersisting() {
        let url = makeFileURL()
        let store = SettingsStore(fileURL: url)
        store.current.cols = 99999
        store.save()
        let reopened = SettingsStore(fileURL: url)
        #expect(reopened.current.cols == TerminalSettings.colsRange.upperBound)
    }
}
