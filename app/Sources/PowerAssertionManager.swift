import Foundation
import IOKit.pwr_mgt

@MainActor
final class PowerAssertionManager {
    private var systemAssertionID: IOPMAssertionID = 0
    private var displayAssertionID: IOPMAssertionID = 0
    private var holdingSystem = false
    private var holdingDisplay = false

    var isHoldingAssertion: Bool {
        holdingSystem
    }

    func activate(mode: AwakeMode, reason: String) -> Bool {
        release()

        var sysID: IOPMAssertionID = 0
        let sysResult = IOPMAssertionCreateWithName(
            kIOPMAssertionTypePreventUserIdleSystemSleep as CFString,
            IOPMAssertionLevel(kIOPMAssertionLevelOn),
            reason as CFString,
            &sysID
        )
        guard sysResult == kIOReturnSuccess else {
            return false
        }
        systemAssertionID = sysID
        holdingSystem = true

        if mode == .systemAndDisplay {
            var dispID: IOPMAssertionID = 0
            let dispResult = IOPMAssertionCreateWithName(
                kIOPMAssertionTypePreventUserIdleDisplaySleep as CFString,
                IOPMAssertionLevel(kIOPMAssertionLevelOn),
                reason as CFString,
                &dispID
            )
            if dispResult == kIOReturnSuccess {
                displayAssertionID = dispID
                holdingDisplay = true
            }
        }

        return true
    }

    func release() {
        if holdingDisplay {
            IOPMAssertionRelease(displayAssertionID)
            displayAssertionID = 0
            holdingDisplay = false
        }
        if holdingSystem {
            IOPMAssertionRelease(systemAssertionID)
            systemAssertionID = 0
            holdingSystem = false
        }
    }

    /// Immediately puts only the display to sleep while keeping system idle sleep prevented.
    func sleepDisplayNow() -> Bool {
        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/usr/bin/pmset")
        task.arguments = ["displaysleepnow"]
        do {
            try task.run()
            task.waitUntilExit()
            return task.terminationStatus == 0
        } catch {
            return false
        }
    }
}
