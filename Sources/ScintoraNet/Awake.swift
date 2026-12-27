// Keeps this Mac from going to sleep by itself while it is on power and other Macs may need its sessions.
import Foundation
import IOKit.ps
import IOKit.pwr_mgt

final class Awake {
    private var hold: IOPMAssertionID?
    static var isOnPower: Bool { guard let i = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(), let s = IOPSGetProvidingPowerSourceType(i)?.takeUnretainedValue() else { return true }; return s as String == kIOPSACPowerValue }
    var isHeld: Bool { hold != nil }
    func set(_ on: Bool) {
        if on, hold == nil { var i = IOPMAssertionID(0); if IOPMAssertionCreateWithName(kIOPMAssertionTypePreventUserIdleSystemSleep as CFString, IOPMAssertionLevel(kIOPMAssertionLevelOn), "Sessions are shared with your other Macs" as CFString, &i) == kIOReturnSuccess { hold = i } }
        else if !on, let h = hold { IOPMAssertionRelease(h); hold = nil }
    }
    deinit { set(false) }
}
