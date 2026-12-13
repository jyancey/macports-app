// SigningIdentityTests.swift - Tests for selecting a local signing identity.
//
// Created by John Yancey on 06/12/2024.
// Copyright © 2026 John Yancey. All rights reserved.
//
import Foundation
import Testing

@testable import PortsKit

@Suite struct SigningIdentityTests {
  @Test func selectsOnlyValidIdentitiesForTheRequestedTeam() async throws {
    let directory = FileManager.default.temporaryDirectory
      .appendingPathComponent("signing-identity-tests-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: directory) }

    func executable(_ name: String, _ body: String) throws {
      let url = directory.appendingPathComponent(name)
      try ("#!/bin/sh\n" + body + "\n").write(to: url, atomically: true, encoding: .utf8)
      try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: url.path)
    }

    try executable(
      "security",
      """
      case "$1" in
        find-identity) printf '%s\\n' "$IDENTITIES" ;;
        find-certificate) printf '%s\\n' '-----BEGIN CERTIFICATE-----' "$5" '-----END CERTIFICATE-----' ;;
        *) exit 1 ;;
      esac
      """)
    try executable(
      "openssl",
      """
      case "$(cat)" in
        *One*) printf '%s\\n' 'sha1 Fingerprint=AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA' 'subject=CN=One,OU=TEAM123,C=US' ;;
        *Two*) printf '%s\\n' 'sha1 Fingerprint=BBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBB' 'subject=CN=Two,OU=TEAM123,C=US' ;;
        *) exit 1 ;;
      esac
      """)

    let script = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
      .deletingLastPathComponent().deletingLastPathComponent()
      .appendingPathComponent("scripts/signing-identity.sh")
    let one = "  1) AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA \"Apple Development: One\""
    let two = "  2) BBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBB \"Developer ID Application: Two\""
    let mismatched = "  1) CCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCCC \"Apple Development: One\""

    func select(_ identities: String, team: String = "TEAM123") async throws -> ProcessOutput {
      var environment = ProcessInfo.processInfo.environment
      environment["PATH"] = directory.path + ":/usr/bin:/bin"
      environment["IDENTITIES"] = identities
      return try await ChildProcess.run(
        URL(fileURLWithPath: "/bin/bash"), arguments: [script.path, team], environment: environment)
    }

    let selected = try await select(one)
    #expect(selected.status == 0)
    #expect(String(decoding: selected.stdout, as: UTF8.self) == String(repeating: "A", count: 40) + "\n")

    for identities in [one, mismatched] {
      let missing = try await select(identities, team: identities == one ? "OTHER" : "TEAM123")
      #expect(missing.status != 0)
      #expect(String(decoding: missing.stderr, as: UTF8.self).contains("No valid"))
    }

    let ambiguous = try await select(one + "\n" + two)
    #expect(ambiguous.status != 0)
    #expect(String(decoding: ambiguous.stderr, as: UTF8.self).contains("Multiple signing identities"))
  }
}
