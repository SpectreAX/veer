import Foundation
import Testing
@testable import VeerCore

/// The validator links GEO data only from a folder it is given: never, implicitly, the user's own
/// `~/Library/Application Support/Veer/core`, so tests and checks cannot depend on that data.
struct GeodataLocationTests {
    @Test func withoutVeerGeodataThereIsNoFolder() {
        #expect(MihomoValidator.locateGeodata([:]) == nil)
    }

    @Test func anEmptyVeerGeodataMeansNone() {
        #expect(MihomoValidator.locateGeodata(["VEER_GEODATA": ""]) == nil)
    }

    @Test func veerGeodataNamesTheFolder() {
        #expect(MihomoValidator.locateGeodata(["VEER_GEODATA": "/tmp/veer-geo"]) == URL(fileURLWithPath: "/tmp/veer-geo"))
    }

    @Test func aDefaultValidatorLinksNoGeodataUnlessTold() {
        guard ProcessInfo.processInfo.environment["VEER_GEODATA"] == nil else { return }
        #expect(MihomoValidator().geodata == nil)
    }
}
