// SPDX-License-Identifier: MPL-2.0
import SwiftUI

// Only one of the bundled runtimes is loaded during the process lifetime.
// Both use the normal SwiftUI lifecycle and the main application's container.
@MainActor
final class MobileEntry: NSObject {
    @objc static func launch() {
        PlayerApp.main()
    }
}
