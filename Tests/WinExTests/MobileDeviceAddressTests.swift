import Foundation
import Testing
@testable import WinEx

/// An iPhone with «Частный адрес Wi‑Fi» advertises itself by an address other than the paired one:
/// WinEx learns it while the phone is awake, to tell the phone asleep on the network.
struct MobileDeviceAddressTests {
    @Test func addressOfAnAdvertisedName() {
        #expect(MobileDeviceLink.Device.address(ofService:
            "C6:1b:b7:73:01:dd@fe80::c41b:b7ff:fe73:1dd-supportsRP-26._apple-mobdev2._tcp.local.") == "c6:1b:b7:73:01:dd")
        #expect(MobileDeviceLink.Device.address(ofService: "90:4c:c5:cd:0a:03@fe80::1") == "90:4c:c5:cd:0a:03")
        #expect(MobileDeviceLink.Device.address(ofService: "no address here") == nil)
        #expect(MobileDeviceLink.Device.address(ofService: "@fe80::1") == nil)
    }

    @Test func pairedAndSeenAddressesBothCount() {
        let udid = "00008140-00092DD23C07001C"
        let seen = [udid: ["c6:1b:b7:73:01:dd"]]
        #expect(MobileDevices.addresses(of: udid, paired: "90:4c:c5:cd:0a:03", seen: seen)
                == ["90:4c:c5:cd:0a:03", "c6:1b:b7:73:01:dd"])
        #expect(MobileDevices.addresses(of: "other", paired: nil, seen: seen).isEmpty)
    }

    @Test func newestAddressFirstOldestDropped() {
        let known = ["a": ["1", "2", "3"], "b": ["x"]]
        let merged = MobileDevices.merging(["a": "3", "c": "z"], into: known, kept: 3)
        #expect(merged["a"] == ["3", "1", "2"])
        #expect(merged["b"] == ["x"])
        #expect(merged["c"] == ["z"])
        #expect(MobileDevices.merging(["a": "4"], into: known, kept: 3)["a"] == ["4", "1", "2"])
    }
}
