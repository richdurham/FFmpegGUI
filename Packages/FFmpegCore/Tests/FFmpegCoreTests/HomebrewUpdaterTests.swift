import XCTest
@testable import FFmpegCore

final class HomebrewUpdaterTests: XCTestCase {
    func testParseBrewInfoUpToDate() throws {
        let json = """
        {
          "formulae": [
            {
              "name": "ffmpeg",
              "versions": { "stable": "9.1" },
              "revision": 0,
              "linked_keg": "9.1",
              "installed": [ { "version": "9.1" } ],
              "outdated": false
            }
          ]
        }
        """
        let info = try HomebrewUpdater.parseBrewInfoJSON(Data(json.utf8))
        XCTAssertEqual(info.installedVersion, "9.1")
        XCTAssertEqual(info.latestVersion, "9.1")
        XCTAssertFalse(info.isOutdated)
    }

    func testParseBrewInfoOutdatedRevisionBump() throws {
        let json = """
        {
          "formulae": [
            {
              "name": "ffmpeg",
              "versions": { "stable": "9.1" },
              "revision": 1,
              "linked_keg": "9.1",
              "installed": [ { "version": "9.1" } ],
              "outdated": true
            }
          ]
        }
        """
        let info = try HomebrewUpdater.parseBrewInfoJSON(Data(json.utf8))
        XCTAssertEqual(info.installedVersion, "9.1")
        XCTAssertEqual(info.latestVersion, "9.1_1")
        XCTAssertTrue(info.isOutdated)
    }

    func testParseBrewInfoOutdatedNewUpstreamVersion() throws {
        let json = """
        {
          "formulae": [
            {
              "name": "ffmpeg",
              "versions": { "stable": "9.2" },
              "revision": 0,
              "linked_keg": "9.1",
              "installed": [ { "version": "9.1" } ],
              "outdated": true
            }
          ]
        }
        """
        let info = try HomebrewUpdater.parseBrewInfoJSON(Data(json.utf8))
        XCTAssertEqual(info.installedVersion, "9.1")
        XCTAssertEqual(info.latestVersion, "9.2")
        XCTAssertTrue(info.isOutdated)
    }

    func testParseBrewInfoFormulaNotInstalled() throws {
        let json = """
        {
          "formulae": [
            {
              "name": "ffmpeg",
              "versions": { "stable": "9.1" },
              "revision": 0,
              "linked_keg": null,
              "installed": [],
              "outdated": false
            }
          ]
        }
        """
        let info = try HomebrewUpdater.parseBrewInfoJSON(Data(json.utf8))
        XCTAssertNil(info.installedVersion)
        XCTAssertEqual(info.latestVersion, "9.1")
        XCTAssertFalse(info.isOutdated)
    }

    func testParseBrewInfoInvalidJSONAndEmptyFormulae() {
        XCTAssertThrowsError(try HomebrewUpdater.parseBrewInfoJSON(Data("not json".utf8))) { error in
            guard case HomebrewUpdateError.invalidResponse = error else {
                return XCTFail("Expected invalidResponse, got \(error)")
            }
        }

        let emptyJSON = """
        { "formulae": [] }
        """
        XCTAssertThrowsError(try HomebrewUpdater.parseBrewInfoJSON(Data(emptyJSON.utf8))) { error in
            guard case HomebrewUpdateError.invalidResponse = error else {
                return XCTFail("Expected invalidResponse, got \(error)")
            }
        }
    }

    func testLocateBrewPaths() {
        let armBrew = HomebrewUpdater.locateBrew(
            environmentPATH: "/usr/bin:/bin",
            isExecutable: { $0 == "/opt/homebrew/bin/brew" }
        )
        XCTAssertEqual(armBrew?.path, "/opt/homebrew/bin/brew")

        let intelBrew = HomebrewUpdater.locateBrew(
            environmentPATH: "/usr/bin:/bin",
            isExecutable: { $0 == "/usr/local/bin/brew" }
        )
        XCTAssertEqual(intelBrew?.path, "/usr/local/bin/brew")

        let pathBrew = HomebrewUpdater.locateBrew(
            environmentPATH: "/custom/brew/bin:/usr/bin",
            isExecutable: { $0 == "/custom/brew/bin/brew" }
        )
        XCTAssertEqual(pathBrew?.path, "/custom/brew/bin/brew")

        let missingBrew = HomebrewUpdater.locateBrew(
            environmentPATH: "/usr/bin:/bin",
            isExecutable: { _ in false }
        )
        XCTAssertNil(missingBrew)
    }

    func testBrewEnvironment() {
        let brewURL = URL(fileURLWithPath: "/custom/homebrew/bin/brew")
        let envNoAuto = HomebrewUpdater.brewEnvironment(
            for: brewURL,
            baseEnvironment: ["PATH": "/custom/existing:/usr/bin"],
            disableAutoUpdate: true
        )
        XCTAssertEqual(envNoAuto["HOMEBREW_NO_COLOR"], "1")
        XCTAssertEqual(envNoAuto["HOMEBREW_NO_ENV_HINTS"], "1")
        XCTAssertEqual(envNoAuto["HOMEBREW_NO_AUTO_UPDATE"], "1")
        XCTAssertTrue(envNoAuto["PATH"]?.hasPrefix("/custom/homebrew/bin:") == true)
        XCTAssertTrue(envNoAuto["PATH"]?.contains("/custom/existing") == true)

        let envWithAuto = HomebrewUpdater.brewEnvironment(
            for: brewURL,
            baseEnvironment: ["PATH": "/usr/bin"],
            disableAutoUpdate: false
        )
        XCTAssertNil(envWithAuto["HOMEBREW_NO_AUTO_UPDATE"])
        XCTAssertEqual(envWithAuto["HOMEBREW_NO_COLOR"], "1")
        XCTAssertEqual(envWithAuto["HOMEBREW_NO_ENV_HINTS"], "1")
    }
}
