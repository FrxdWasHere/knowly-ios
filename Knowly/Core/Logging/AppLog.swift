import Foundation
import os

/// Thin logging wrapper. No analytics, no tracking, no network logging.
/// Never log user content, tokens, or credentials.
struct AppLog {
    private let logger = Logger(subsystem: "com.FrxdWasHere.knowly", category: "app")

    func info(_ message: String) { logger.info("\(message, privacy: .public)") }
    func error(_ message: String) { logger.error("\(message, privacy: .public)") }
}
