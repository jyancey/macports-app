// PackageVersionTests.swift - Tests for choosing the packaged app version.
//
// Created by John Yancey on 06/12/2024.
// Copyright © 2026 John Yancey. All rights reserved.
//
import Foundation
import Testing

@testable import PortsKit

@Suite struct PackageVersionTests {
  @Test func defaultsToTheSourceVersionAndHonorsAnExplicitVersion() async throws {
    let fm = FileManager.default
    let root = fm.temporaryDirectory
      .appendingPathComponent("package-version-tests-\(UUID().uuidString)", isDirectory: true)
    defer { try? fm.removeItem(at: root) }
    let scripts = root.appendingPathComponent("scripts")
    let app = root.appendingPathComponent("Sources/PortsApp")
    let privileged = root.appendingPathComponent("Sources/PortsKit/Privileged")
    let bin = root.appendingPathComponent("bin")
    for directory in [scripts, app, privileged, bin] {
      try fm.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    let repository = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
      .deletingLastPathComponent().deletingLastPathComponent()
    let script = scripts.appendingPathComponent("package.sh")
    try fm.copyItem(at: repository.appendingPathComponent("scripts/package.sh"), to: script)
    let appSource = app.appendingPathComponent("PortsApp.swift")
    try """
      Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0.5.4"
      """.write(to: appSource, atomically: true, encoding: .utf8)
    try "static let teamID = \"TEAM123\"\n".write(
      to: privileged.appendingPathComponent("PrivilegedCommand.swift"), atomically: true,
      encoding: .utf8)
    let swift = bin.appendingPathComponent("swift")
    try "#!/bin/sh\nexit 42\n".write(to: swift, atomically: true, encoding: .utf8)
    try fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: swift.path)

    var environment = ProcessInfo.processInfo.environment
    environment["PATH"] = bin.path + ":/usr/bin:/bin"
    environment["SIGN_IDENTITY"] = "-"
    func package(_ arguments: [String] = []) async throws -> ProcessOutput {
      try await ChildProcess.run(
        URL(fileURLWithPath: "/bin/bash"), arguments: [script.path] + arguments,
        environment: environment)
    }

    let fallback = try await package()
    #expect(fallback.status == 42)
    #expect(String(decoding: fallback.stdout, as: UTF8.self).contains("version 0.5.4"))

    let explicit = try await package(["v1.2.3"])
    #expect(explicit.status == 42)
    #expect(String(decoding: explicit.stdout, as: UTF8.self).contains("version 1.2.3"))

    try "// No fallback version\n".write(to: appSource, atomically: true, encoding: .utf8)
    let missing = try await package()
    #expect(missing.status != 0 && missing.status != 42)
    #expect(String(decoding: missing.stderr, as: UTF8.self).contains("Could not determine"))

    let explicitWithoutFallback = try await package(["1.2.3"])
    #expect(explicitWithoutFallback.status == 42)
    #expect(String(decoding: explicitWithoutFallback.stdout, as: UTF8.self).contains("version 1.2.3"))
  }
}
