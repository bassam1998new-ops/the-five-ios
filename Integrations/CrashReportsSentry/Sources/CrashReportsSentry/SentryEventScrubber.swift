import CoreObservability
import Foundation
import os
import Sentry

/// Rebuilds an event from allowed diagnostic fields. Raw SDK text, tags and fingerprints are never trusted.
/// Only a locally created, typed error report can supply the transport tags that leave the phone.
public enum SentryEventScrubber {
    static let hidden = "hidden"
    private static let pending = OSAllocatedUnfairLock(initialState: [String: UnexpectedErrorReport]())

    /// At most 64 app-generated events may await beforeSend. On overflow discard older metadata, not privacy.
    static func remember(_ report: UnexpectedErrorReport, for event: Event) {
        let id = event.eventId.sentryIdString
        pending.withLock { reports in
            if reports.count >= 64 {
                reports.removeAll(keepingCapacity: true)
            }
            reports[id] = report
        }
    }

    @Sendable
    public static func scrub(_ event: Event) -> Event? {
        let id = event.eventId.sentryIdString
        let report = pending.withLock { $0.removeValue(forKey: id) }
        let clean = Event(level: event.level)
        clean.eventId = event.eventId
        clean.timestamp = event.timestamp
        clean.platform = "cocoa"
        clean.context = event.context.map(safeContext)
        clean.environment = allowed(
            event.environment, in: ["staging", "production", "development", "test", "qa", "preview", "unknown"]
        )
        clean.releaseName = matching(
            event.releaseName, #"^space\.thefive\.app@[0-9]+(?:\.[0-9]+){0,3}\+[0-9]+(?:\.[0-9]+){0,3}$"#
        )
        clean.dist = matching(event.dist, versionPattern)

        if let report {
            clean.tags = report.tags
            clean.fingerprint = report.fingerprint
            clean.exceptions = [Exception(value: hidden, type: report.name)]
        } else {
            // A native event has no typed app report. Never forward its arbitrary tags or fingerprint.
            let exceptions = event.exceptions?.map(nativeException) ?? []
            clean.exceptions = exceptions.isEmpty ? [Exception(value: hidden, type: "NativeDiagnostic")] : exceptions
            clean.threads = event.threads?.map { thread in
                let safe = SentryThread(threadId: thread.threadId)
                safe.crashed = thread.crashed
                safe.current = thread.current
                safe.isMain = thread.isMain
                if let stack = thread.stacktrace {
                    stack.frames = safeFrames(stack.frames)
                    stack.registers = [:]
                    safe.stacktrace = stack
                }
                return safe
            }
            if let stack = event.stacktrace {
                stack.frames = safeFrames(stack.frames)
                stack.registers = [:]
                clean.stacktrace = stack
            }
            clean.debugMeta = event.debugMeta?.compactMap { image in
                guard let rawID = image.debugID, let id = UUID(uuidString: rawID) else { return nil }
                let safe = DebugMeta()
                safe.debugID = id.uuidString.lowercased()
                safe.type = allowed(image.type, in: ["macho", "elf", "pe"])
                safe.imageAddress = address(image.imageAddress)
                safe.imageVmAddress = address(image.imageVmAddress)
                safe.imageSize = image.imageSize
                return safe
            }
        }
        return clean
    }

    private static func nativeException(_ raw: Exception) -> Exception {
        let known = [
            "NSRangeException", "NSInvalidArgumentException", "NSInternalInconsistencyException",
            "NSGenericException", "NSMallocException", "EXC_BAD_ACCESS", "EXC_CRASH",
            "EXC_BREAKPOINT", "EXC_RESOURCE", "EXC_BAD_INSTRUCTION",
            "SIGABRT", "SIGSEGV", "SIGILL", "SIGBUS", "SIGTRAP", "SIGFPE", "App Hang",
        ]
        let safe = Exception(value: hidden, type: allowed(raw.type, in: known) ?? hidden)
        safe.threadId = raw.threadId
        if let mechanism = raw.mechanism {
            let kind = allowed(mechanism.type, in: ["nsexception", "signal", "mach", "app_hang", "generic"])
            let kept = Mechanism(type: kind ?? hidden)
            kept.handled = mechanism.handled
            kept.synthetic = mechanism.synthetic
            safe.mechanism = kept
        }
        if let stack = raw.stacktrace {
            stack.frames = safeFrames(stack.frames)
            stack.registers = [:]
            safe.stacktrace = stack
        }
        return safe
    }

    /// Symbolication can use the image IDs and addresses. No raw filename, source, function, module or variables.
    private static func safeFrames(_ frames: [Frame]) -> [Frame] {
        frames.map { raw in
            let safe = Frame()
            safe.instructionAddress = address(raw.instructionAddress)
            safe.symbolAddress = address(raw.symbolAddress)
            safe.imageAddress = address(raw.imageAddress)
            safe.inApp = raw.inApp.map { NSNumber(value: $0.boolValue) }
            return safe
        }
    }

    private static let versionPattern = #"^[0-9]{1,8}(?:\.[0-9]{1,8}){0,3}$"#

    private static func safeContext(_ context: [String: [String: Any]]) -> [String: [String: Any]] {
        var result: [String: [String: Any]] = [:]
        var app: [String: Any] = [:]
        app["app_identifier"] = allowed(context["app"]?["app_identifier"] as? String, in: ["space.thefive.app"])
        for key in ["app_version", "app_build"] {
            app[key] = matching(context["app"]?[key] as? String, versionPattern)
        }
        if !app.isEmpty {
            result["app"] = app
        }

        var device: [String: Any] = [:]
        device["family"] = allowed(context["device"]?["family"] as? String, in: ["iOS", "iPhone", "iPad", "iPod"])
        device["arch"] = allowed(context["device"]?["arch"] as? String, in: ["arm64", "arm64e", "x86_64", "armv7"])
        device["model"] = matching(
            context["device"]?["model"] as? String,
            #"^(iPhone|iPad|iPod)([0-9]{1,2},[0-9]{1,3}| [0-9]{1,2}( Pro Max| Pro| Plus| mini| Air|e)?)?$"#
        )
        device["model_id"] = matching(
            context["device"]?["model_id"] as? String, #"^(iPhone|iPad|iPod)[0-9]{1,2},[0-9]{1,3}$"#
        )
        device["simulator"] = context["device"]?["simulator"] as? Bool
        if !device.isEmpty {
            result["device"] = device
        }

        var os: [String: Any] = [:]
        os["name"] = allowed(context["os"]?["name"] as? String, in: ["iOS", "iPadOS", "Darwin", "macOS"])
        os["version"] = matching(context["os"]?["version"] as? String, versionPattern)
        os["build"] = matching(context["os"]?["build"] as? String, #"^[0-9]{1,3}[A-Z][0-9]{1,5}[a-z]?$"#)
        if !os.isEmpty {
            result["os"] = os
        }
        return result
    }

    private static func allowed(_ value: String?, in choices: [String]) -> String? {
        guard let value, choices.contains(value) else { return nil }
        return value
    }

    private static func matching(_ value: String?, _ pattern: String) -> String? {
        guard let value, value.utf8.count <= 96,
              value.range(of: pattern, options: .regularExpression) == (value.startIndex ..< value.endIndex)
        else { return nil }
        return value
    }

    private static func address(_ value: String?) -> String? {
        matching(value, #"^0x[0-9a-fA-F]{1,16}$"#)
    }
}
