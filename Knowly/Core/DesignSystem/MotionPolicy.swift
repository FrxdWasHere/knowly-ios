import Foundation
import SwiftUI

/// Three-state motion (PR #92 behaviour, Phase 0 follow-up doc 01 section 6):
/// OS Reduce Motion, explicit in-app Reduced motion, and Potato Mode are
/// distinct. Potato alone still animates loading indicators; either explicit
/// signal stops them. Potato Mode is device-local and never syncs.
struct MotionPolicy: Equatable {
    var osReduceMotion: Bool
    var inAppReduceMotion: Bool
    var potatoMode: Bool

    /// Decorative/entrance animation runs only when no signal is active.
    var allowsDecorativeAnimation: Bool {
        !osReduceMotion && !inAppReduceMotion && !potatoMode
    }

    /// Loading spinners survive Potato alone, never an explicit reduce signal.
    var allowsLoadingSpinner: Bool {
        !osReduceMotion && !inAppReduceMotion
    }

    /// Effective duration for a token; zero when decorative motion is off.
    func duration(milliseconds token: Double) -> Double {
        allowsDecorativeAnimation ? token : 0
    }

    /// SwiftUI animations take SECONDS. Use this, never the raw ms token.
    func animation(milliseconds token: Double) -> Animation? {
        guard allowsDecorativeAnimation else { return nil }
        return .easeInOut(duration: token / 1000)
    }
}
