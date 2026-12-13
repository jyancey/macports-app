// ReleaseNotesTests.swift - Tests for validating release tags and notes.
//
// Created by John Yancey on 06/12/2024.
// Copyright © 2026 John Yancey. All rights reserved.
//
import Foundation
import Testing

@testable import PortsKit

@Suite struct ReleaseNotesTests {
  @Test func validatesVersionsAndLocalAndRemoteTags() async throws {
    let fm = FileManager.default
    let root = fm.temporaryDirectory
      .appendingPathComponent("release-notes-tests-\(UUID().uuidString)", isDirectory: true)
    defer { try? fm.removeItem(at: root) }
    let scripts = root.appendingPathComponent("scripts")
    let app = root.appendingPathComponent("Sources/PortsApp")
    let bin = root.appendingPathComponent("bin")
    for directory in [scripts, app, bin] {
      try fm.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    let repository = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
      .deletingLastPathComponent().deletingLastPathComponent()
    let script = scripts.appendingPathComponent("release-notes.sh")
    try fm.copyItem(at: repository.appendingPathComponent("scripts/release-notes.sh"), to: script)
    let appSource = app.appendingPathComponent("PortsApp.swift")
    func writeVersions(_ short: String, _ build: String) throws {
      try """
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "\(short)"
        Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "\(build)"
        """.write(to: appSource, atomically: true, encoding: .utf8)
    }
    try writeVersions("0.5.4", "0.5.4")

    let git = bin.appendingPathComponent("git")
    try """
      #!/bin/sh
      case "$1" in
        check-ref-format) exit 0 ;;
        rev-parse)
          case "$3" in
            HEAD*) echo "$HEAD_COMMIT" ;;
            *'^{commit}') echo "$TAG_COMMIT" ;;
            *) [ "$LIGHTWEIGHT" = 1 ] && echo "$TAG_COMMIT" || echo "$TAG_OBJECT" ;;
          esac ;;
        ls-remote)
          if [ "$REMOTE_DOWN" = 1 ]; then echo "remote unavailable" >&2; exit 1; fi
          if [ "$LIGHTWEIGHT" = 1 ]; then
            printf '%s\\t%s\\n' "$REMOTE_COMMIT" "$4"
          else
            printf '%s\\t%s\\n' "$REMOTE_TAG" "$4" "$REMOTE_COMMIT" "$5"
          fi ;;
        cat-file) [ "$LIGHTWEIGHT" = 1 ] && echo commit || echo tag ;;
        for-each-ref) echo "Release notes" ;;
        *) exit 1 ;;
      esac
      """.write(to: git, atomically: true, encoding: .utf8)
    try fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: git.path)

    var environment = ProcessInfo.processInfo.environment
    environment["PATH"] = bin.path + ":/usr/bin:/bin"
    environment["HEAD_COMMIT"] = "commit"
    environment["TAG_COMMIT"] = "commit"
    environment["TAG_OBJECT"] = "tag-object"
    environment["REMOTE_COMMIT"] = "commit"
    environment["REMOTE_TAG"] = "tag-object"
    func notes(_ overrides: [String: String] = [:]) async throws -> ProcessOutput {
      try await ChildProcess.run(
        URL(fileURLWithPath: "/bin/bash"), arguments: [script.path, "0.5.4"],
        environment: environment.merging(overrides) { _, override in override })
    }

    let valid = try await notes()
    #expect(valid.status == 0)
    #expect(String(decoding: valid.stdout, as: UTF8.self) == "Release notes\n")

    let lightweight = try await notes(["LIGHTWEIGHT": "1"])
    #expect(lightweight.status == 0)
    #expect(String(decoding: lightweight.stdout, as: UTF8.self) == "Release 0.5.4\n")

    for overrides in [
      ["TAG_COMMIT": "other"], ["REMOTE_COMMIT": "other"],
      ["REMOTE_TAG": "other"], ["REMOTE_DOWN": "1"],
    ] {
      let failed = try await notes(overrides)
      #expect(failed.status != 0)
      #expect(!failed.stderr.isEmpty)
    }

    try writeVersions("0.5.4", "0.5.3")
    let mismatched = try await notes()
    #expect(mismatched.status != 0)
    #expect(String(decoding: mismatched.stderr, as: UTF8.self).contains("CFBundleVersion"))
  }
}
