import Foundation
import os
#if DEBUG || MOTION_PROBE
import QuartzCore
#if os(macOS)
import AppKit
#endif
#endif

/// Animation intervals for the hitch metrics (1.5, "absolutely smooth"): each named moment a
/// control opens or closes something is an os_signpost animation interval, so Instruments'
/// Animation Hitches and XCTOSSignpostMetric in SmoothnessPerfUITests can score it (hitch
/// time per second, worst hitch). Free when nothing listens; nothing is drawn.
///
/// In a Debug build launched with `-vory-frame-gaps`, each interval is also timed frame by frame (`FrameGapProbe`):
/// the simulator gives XCTest an interval's duration but no hitch figures, so the probe counts them itself.
enum Smooth {
    private static let poster = OSSignposter(subsystem: "Vory", category: "Smooth")
    nonisolated(unsafe) private static var open: [String: OSSignpostIntervalState] = [:]
    private static let lock = NSLock()

    /// Marks a short animation: the interval runs for `seconds` from now (the transition's
    /// length plus a little settle), then ends itself.
    static func animate(_ name: StaticString, for seconds: Double = 0.7) {
        let state = poster.beginAnimationInterval(name)
        #if DEBUG || MOTION_PROBE
        FrameGapProbe.begin("\(name)")
        #endif
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds) {
            poster.endInterval(name, state)
            #if DEBUG || MOTION_PROBE
            FrameGapProbe.end("\(name)")
            #endif
        }
    }

    /// A long interval with an explicit end (a whole turn): `end` with the same name closes it.
    static func begin(_ name: StaticString) {
        let key = "\(name)"
        lock.lock(); defer { lock.unlock() }
        guard open[key] == nil else { return }
        open[key] = poster.beginAnimationInterval(name)
        #if DEBUG || MOTION_PROBE
        FrameGapProbe.begin(key)
        #endif
    }

    static func end(_ name: StaticString) {
        let key = "\(name)"
        lock.lock(); let state = open.removeValue(forKey: key); lock.unlock()
        if let state {
            poster.endInterval(name, state)
            #if DEBUG || MOTION_PROBE
            FrameGapProbe.end(key)
            #endif
        }
    }
}

// Also in a Release build that carries `MOTION_PROBE` on its xcodebuild command
// line (SWIFT_ACTIVE_COMPILATION_CONDITIONS), for the timed runs only. The shipping build carries no such flag.
#if DEBUG || MOTION_PROBE
/// Debug builds only, and only with the `-vory-frame-gaps` launch argument: while a named `Smooth` interval is open, a
/// display link times every frame. A frame that comes more than 1.5 frame lengths after the one before is late; its time
/// past one frame length is its excess. When the interval ends, one line goes to `frame-gaps.jsonl` in the app's Caches
/// folder: the interval's name, its frames, its late frames, their excess in milliseconds, the frame length and the
/// interval's length. The file starts empty with each launch. Nothing runs without the argument, and nothing of this is
/// in a Release build.
@MainActor final class FrameGapProbe: NSObject {
    nonisolated static let argument = "-vory-frame-gaps"
    nonisolated static let fileName = "frame-gaps.jsonl"
    nonisolated static let isOn = ProcessInfo.processInfo.arguments.contains(argument)

    private static let shared = FrameGapProbe()

    private struct Tally {
        var start: CFTimeInterval
        var frames = 0
        var late = 0
        var excess: CFTimeInterval = 0
    }
    private var tallies: [String: Tally] = [:]
    private var last: CFTimeInterval?
    private var frameLength: CFTimeInterval = 1.0 / 60
    private var link: CADisplayLink?
    private var fileReady = false

    /// From any thread: the probe itself lives on the main thread.
    nonisolated static func begin(_ name: String) {
        guard isOn else { return }
        onMain { shared.start(name) }
    }

    nonisolated static func end(_ name: String) {
        guard isOn else { return }
        onMain { shared.finish(name) }
    }

    private nonisolated static func onMain(_ work: @escaping @MainActor @Sendable () -> Void) {
        if Thread.isMainThread { MainActor.assumeIsolated { work() } } else { DispatchQueue.main.async { work() } }
    }

    private func start(_ name: String) {
        guard tallies[name] == nil else { return }
        tallies[name] = Tally(start: CACurrentMediaTime())
        guard link == nil else { return }
        last = nil
        #if os(iOS)
        let l = CADisplayLink(target: self, selector: #selector(tick(_:)))
        #else
        guard let l = NSScreen.main?.displayLink(target: self, selector: #selector(tick(_:))) else { return }
        #endif
        l.add(to: .main, forMode: .common)
        link = l
    }

    private func finish(_ name: String) {
        guard let t = tallies.removeValue(forKey: name) else { return }
        write(name: name, tally: t, length: CACurrentMediaTime() - t.start)
        if tallies.isEmpty { link?.invalidate(); link = nil; last = nil }
    }

    @objc private func tick(_ l: CADisplayLink) {
        let expected = l.targetTimestamp - l.timestamp
        if expected > 0 { frameLength = expected }
        defer { last = l.timestamp }
        guard let previous = last else { return }
        let gap = l.timestamp - previous
        let isLate = gap > frameLength * 1.5
        for key in tallies.keys {
            tallies[key]?.frames += 1
            if isLate {
                tallies[key]?.late += 1
                tallies[key]?.excess += gap - frameLength
            }
        }
    }

    private func write(name: String, tally t: Tally, length: CFTimeInterval) {
        guard let dir = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first else { return }
        let url = dir.appendingPathComponent(Self.fileName)
        if !fileReady {
            fileReady = true
            FileManager.default.createFile(atPath: url.path, contents: Data())
        }
        let line = String(format: "{\"name\":\"%@\",\"frames\":%d,\"late\":%d,\"excessMs\":%.1f,\"frameMs\":%.2f,\"seconds\":%.3f}\n",
                          name, t.frames, t.late, t.excess * 1000, frameLength * 1000, length)
        guard let data = line.data(using: .utf8), let h = try? FileHandle(forWritingTo: url) else { return }
        defer { try? h.close() }
        _ = try? h.seekToEnd()
        try? h.write(contentsOf: data)
    }
}
#endif
