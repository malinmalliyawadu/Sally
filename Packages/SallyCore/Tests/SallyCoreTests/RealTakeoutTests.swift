import Foundation
import Testing
@testable import SallyCore

/// Opt-in check against real Takeout exports on this machine. Skipped unless
/// SALLY_TAKEOUT_PATHS lists one or more export folders or zips, separated by colons:
///
///     SALLY_TAKEOUT_PATHS="$HOME/Downloads/Takeout:$HOME/Downloads/Takeout-2" swift test --filter "Real Takeout"
///
/// It prints counts only (lists, coordinate sources, issue reasons and rows), never a place
/// name, note, address or link, because exports are personal data.
private let realTakeoutPaths: [URL]? = {
    guard let raw = ProcessInfo.processInfo.environment["SALLY_TAKEOUT_PATHS"], !raw.isEmpty else { return nil }
    let urls = raw.split(separator: ":").map { URL(fileURLWithPath: String($0)) }
    return urls.isEmpty ? nil : urls
}()

@Suite("Real Takeout exports", .enabled(if: realTakeoutPaths != nil))
struct RealTakeoutTests {
    @Test func `real exports import cleanly`() throws {
        let urls = try #require(realTakeoutPaths)
        let result = GoogleTakeout.importFiles(at: urls)

        print("Real Takeout: \(result.pins.count) pins, \(result.ignoredFileCount) files ignored")
        for list in result.lists { print("  list \(list.id) -> \(list.name): \(list.count)") }
        for file in result.files { print("  file \(file.path): \(file.kind), \(file.placeCount) places") }
        let exact = result.pins.filter { $0.coordinateSource == .exact }.count
        let approximate = result.pins.filter { $0.coordinateSource == .approximate }.count
        print("  coordinates: \(exact) exact, \(approximate) approximate, \(result.pins.count - exact - approximate) none")
        print("  needs geocoding: \(result.pins.filter(\.needsGeocoding).count)")
        print("  can refine: \(result.pins.filter(\.canRefine).count)")
        print("  needs a name: \(result.pins.filter(\.needsName).count)")
        print("  in more than one list: \(result.pins.filter { $0.listNames.count > 1 }.count)")
        // How far the feature id's S2 cell is from the place, where an exact position is known.
        let errors = result.pins.compactMap { pin -> Double? in
            guard pin.coordinateSource == .exact, let exact = pin.coordinate,
                  let hexA = pin.googleFeatureID?.split(separator: ":").first,
                  let cell = S2Cell(hex: hexA) else { return nil }
            return Geo.distance(exact, cell.center)
        }.sorted()
        if !errors.isEmpty {
            print("  feature id error vs exact, metres: \(errors.map { Int($0.rounded()) })")
        }
        for issue in result.issues { print("  issue \(issue.reason.rawValue): \(issue.file) row \(issue.row.map(String.init) ?? "-")") }

        #expect(!result.foundNoSavedPlaces)
        #expect(!result.issues.contains { $0.reason == .fileUnreadable && $0.file.hasSuffix(".csv") })
        #expect(result.pins.allSatisfy { !$0.listNames.isEmpty })
        #expect(Set(result.pins.map(\.stableKey)).count == result.pins.count)
        // Every pin with a coordinate has a valid one.
        #expect(result.pins.compactMap(\.coordinate).allSatisfy { abs($0.lat) <= 90 && abs($0.lon) <= 180 })
    }
}
