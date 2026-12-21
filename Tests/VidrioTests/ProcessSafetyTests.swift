import Testing
import Foundation
@testable import Vidrio

struct ProcessLaunchTests {
    private func withFile(
        _ bytes: [UInt8], permissions: Int, _ body: (String) throws -> Void
    ) throws {
        let fm = FileManager.default
        let url = fm.temporaryDirectory.appendingPathComponent("vidrio-tests-\(UUID().uuidString)")
        defer { try? fm.removeItem(at: url) }
        try Data(bytes).write(to: url)
        try fm.setAttributes([.posixPermissions: permissions], ofItemAtPath: url.path)
        try body(url.path)
    }

    @Test func testLoginArgv0() {
        #expect(ShellLaunch.loginArgv0(forShell: "/bin/zsh") == "-zsh")
        #expect(ShellLaunch.loginArgv0(forShell: "/opt/homebrew/bin/fish") == "-fish")
    }

    @Test func testBinaryRunsDirectly() {
        #expect(ScriptLaunch.resolve(path: "/bin/ls") == ScriptLaunch(executable: "/bin/ls", args: []))
    }

    @Test func testExecutableShebangRunsDirectly() throws {
        try withFile(Array("#!/usr/bin/env python3\n".utf8), permissions: 0o755) { path in
            #expect(ScriptLaunch.resolve(path: path) == ScriptLaunch(executable: path, args: []))
        }
    }

    @Test func testNonExecutableScriptUsesBash() throws {
        try withFile(Array("#!/bin/sh\n".utf8), permissions: 0o644) { path in
            #expect(ScriptLaunch.resolve(path: path) == ScriptLaunch(executable: "/bin/bash", args: [path]))
        }
    }

    @Test func testExecutableWithoutShebangUsesBash() throws {
        try withFile(Array("echo hi\n".utf8), permissions: 0o755) { path in
            #expect(ScriptLaunch.resolve(path: path) == ScriptLaunch(executable: "/bin/bash", args: [path]))
        }
    }

    @Test func testDecodesWaitStatus() {
        #expect(ProcessExit(waitStatus: 0) == .exited(0))
        #expect(ProcessExit(waitStatus: 0).isSuccess)
        #expect(ProcessExit(waitStatus: 126 << 8) == .exited(126))
        #expect(!ProcessExit(waitStatus: 126 << 8).isSuccess)
        #expect(ProcessExit(waitStatus: 9) == .signaled(9))
        #expect(ProcessExit(waitStatus: nil) == .unknown)
    }
}

struct CloseConfirmationTests {
    @Test func testNamesDistinctPrograms() {
        #expect(CloseConfirmation.informativeText(for: ["claude"])
            == "“claude” is still running and will be stopped.")
        #expect(CloseConfirmation.informativeText(for: ["claude", "claude"])
            == "“claude” is still running and will be stopped.")
        #expect(CloseConfirmation.informativeText(for: ["a", "b", "c"])
            == "“a”, “b” and “c” are still running and will be stopped.")
        #expect(CloseConfirmation.informativeText(for: ["a", "b", "c", "d", "e"])
            == "“a”, “b”, “c” and 2 more are still running and will be stopped.")
    }
}

struct ScrollbackTests {
    @Test func testSettingDefaultsAndClamps() throws {
        let old = try JSONDecoder().decode(TerminalSettings.self, from: Data(#"{"cols": 80}"#.utf8))
        #expect(old.scrollbackLines == TerminalSettings.defaultScrollbackLines)
        let high = try JSONDecoder().decode(
            TerminalSettings.self, from: Data(#"{"scrollbackLines": 99999999}"#.utf8)
        )
        #expect(high.scrollbackLines == TerminalSettings.scrollbackRange.upperBound)
    }

    @Test func testThumbTracksPosition() {
        #expect(ScrollIndicatorView.thumbOriginY(position: 1, trackHeight: 100, thumbHeight: 20) == 0)
        #expect(ScrollIndicatorView.thumbOriginY(position: 0, trackHeight: 100, thumbHeight: 20) == 80)
        #expect(ScrollIndicatorView.thumbOriginY(position: 0.5, trackHeight: 100, thumbHeight: 20) == 40)
    }
}
