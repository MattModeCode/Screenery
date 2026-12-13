import AppKit
import IOKit.ps
import QuartzCore

// Process counters exclude WindowServer, display power and the rest of the app.
// ri_energy_nj counts CPU energy. A zero GPU counter can mean unavailable.
// https://github.com/apple-oss-distributions/xnu/blob/main/doc/observability/recount.md
private struct Sample {
    let time = CACurrentMediaTime()
    var usage = rusage_info_v6()
    var cpu = rusage()
    var gpu: UInt64?

    init() {
        let result = withUnsafeMutablePointer(to: &usage) {
            $0.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) {
                proc_pid_rusage(getpid(), RUSAGE_INFO_V6, $0)
            }
        }
        precondition(result == 0 && getrusage(RUSAGE_SELF, &cpu) == 0, "Cannot read process counters")
        var power = task_power_info_v2_data_t()
        var count = mach_msg_type_number_t(MemoryLayout.size(ofValue: power) / MemoryLayout<integer_t>.stride)
        let status = withUnsafeMutablePointer(to: &power) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                task_info(mach_task_self_, task_flavor_t(TASK_POWER_INFO_V2), $0, &count)
            }
        }
        if status == KERN_SUCCESS { gpu = power.gpu_energy.task_gpu_utilisation }
    }

    var seconds: Double {
        Double(cpu.ru_utime.tv_sec + cpu.ru_stime.tv_sec)
            + Double(cpu.ru_utime.tv_usec + cpu.ru_stime.tv_usec) / 1_000_000
    }
}

@main @MainActor
private final class Benchmark: NSObject, NSWindowDelegate {
    private var hidden = false
    private var frames = 0
    private var redraw: Timer?

    static func main() {
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        Task { @MainActor in
            await Benchmark().measure()
            app.terminate(nil)
        }
        app.run()
    }

    func windowDidChangeOcclusionState(_ notification: Notification) {
        if let window = notification.object as? NSWindow, !window.occlusionState.contains(.visible) {
            hidden = true
        }
    }

    // A continuous app-side redraw reference, not a comparison against another
    // wallpaper app. Both modes display the exact same Core Animation tree.
    // Only the reference also rasterizes its presentation layer at backing
    // resolution. Frame counts track completed CPU redraws, not display fps.
    private func startRedraw(_ view: LandscapeView, width: Int, height: Int, scale: CGFloat) {
        guard let context = CGContext(data: nil, width: width, height: height,
            bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.premultipliedFirst.rawValue)
        else { fatalError("Cannot create the redraw surface") }
        context.scaleBy(x: scale, y: scale)
        let draw: @MainActor @Sendable () -> Void = {
            autoreleasepool {
                guard let layer = view.layer?.presentation() else { fatalError("No presentation layer") }
                layer.render(in: context)
                self.frames += 1
            }
        }
        redraw = Timer.scheduledTimer(withTimeInterval: 1 / 30.0, repeats: true) { _ in
            MainActor.assumeIsolated { draw() }
        }
    }

    private func measure() async {
        let args = CommandLine.arguments
        guard args.count == 4, let index = Int(args[1]), Scene.presets.indices.contains(index),
              ["play", "paused", "redraw"].contains(args[2]), let duration = Double(args[3]),
              (1...3600).contains(duration), let screen = NSScreen.main else {
            fatalError("Run Tests/benchmark.sh with a duration in seconds (1 to 3600) in a desktop session.")
        }
        let mode = args[2], scene = Scene.presets[index]
        precondition(Bundle(for: LandscapeView.self).url(forResource: String(index), withExtension: "jpg") != nil,
                     "Missing scene artwork")
        let window = NSWindow(contentRect: screen.frame, styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.hasShadow = false
        window.ignoresMouseEvents = true
        window.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
        window.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopWindow)) + 1)
        window.setFrame(screen.frame, display: false)
        window.delegate = self
        let view = LandscapeView(frame: CGRect(origin: .zero, size: screen.frame.size), scene: scene)
        window.contentView = view
        window.orderFrontRegardless()
        view.play(mode != "paused")
        let scale = window.backingScaleFactor
        let width = Int(view.bounds.width * scale), height = Int(view.bounds.height * scale)
        if mode == "redraw" { startRedraw(view, width: width, height: height, scale: scale) }
        // Exclude startup, image decoding and the first rasterization.
        try? await Task.sleep(for: .seconds(1))
        let process = ProcessInfo.processInfo
        let battery = IOPSCopyPowerSourcesInfo().map {
            IOPSGetProvidingPowerSourceType($0.takeRetainedValue()).takeUnretainedValue() as String == kIOPSBatteryPowerValue
        } ?? false
        hidden = !window.occlusionState.contains(.visible)
        frames = 0
        let start = Sample()
        try? await Task.sleep(for: .seconds(duration))
        let end = Sample()
        redraw?.invalidate()
        let elapsed = end.time - start.time
        let cpu = (end.seconds - start.seconds) * 100 / elapsed
        let rss = Double(end.usage.ri_resident_size) / 1_048_576
        let footprint = Double(end.usage.ri_phys_footprint) / 1_048_576
        let energy = Double(end.usage.ri_energy_nj - start.usage.ri_energy_nj) / 1_000_000
        var gpu = "n/a"
        if let a = start.gpu, let b = end.gpu, b > a { gpu = String(format: "%.4f", Double(b - a) / 1e6) }
        let visible = !hidden && window.occlusionState.contains(.visible)
        let reduced = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        let values = String(format: "%.3f %.4f %.2f %.2f %.5f", elapsed, cpu, rss, footprint, energy)
        print("\(index) \(mode) \(width)x\(height) \(values) \(gpu) \(frames) \(visible) \(battery) \(process.isLowPowerModeEnabled) \(process.thermalState.rawValue) \(reduced)")
        window.close()
    }
}
