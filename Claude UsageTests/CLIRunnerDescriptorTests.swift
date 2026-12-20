//
//  CLIRunnerDescriptorTests.swift
//  Claude UsageTests
//
//  #393: releasing a Pipe does not close its descriptors. The provider CLI
//  runners must close theirs, or every refresh leaks a few fds.
//

import XCTest
@testable import Claude_Usage

final class CLIRunnerDescriptorTests: XCTestCase {

    private func openDescriptorCount() -> Int {
        (try? FileManager.default.contentsOfDirectory(atPath: "/dev/fd").count) ?? -1
    }

    func testAntigravityRunnerDoesNotLeakDescriptors() async throws {
        // Warm up once so lazily opened descriptors don't count as a leak.
        _ = try await AntigravityProcessRunner.run(executable: URL(fileURLWithPath: "/bin/echo"), arguments: ["warm"], timeout: 5)
        let before = openDescriptorCount()
        for _ in 0..<150 {
            _ = try await AntigravityProcessRunner.run(executable: URL(fileURLWithPath: "/bin/echo"), arguments: ["hi"], timeout: 5)
        }
        let after = openDescriptorCount()
        XCTAssertLessThanOrEqual(after - before, 4, "leaked \(after - before) fds over 150 runs")
    }

    func testMuseRunnerDoesNotLeakDescriptors() async throws {
        let service = MuseCLIService.shared
        _ = try await service.runProcess(executable: "/bin/echo", arguments: ["warm"], timeoutSeconds: 5)
        let before = openDescriptorCount()
        for _ in 0..<150 {
            _ = try await service.runProcess(executable: "/bin/echo", arguments: ["hi"], timeoutSeconds: 5)
        }
        let after = openDescriptorCount()
        XCTAssertLessThanOrEqual(after - before, 4, "leaked \(after - before) fds over 150 runs")
    }
}
