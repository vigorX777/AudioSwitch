import AppKit
import AudioSwitchCore
import Combine
import SwiftUI

@MainActor
final class AudioSwitchStatusController: NSObject, NSPopoverDelegate {
    private let audioDeviceService = AudioDeviceService()
    private let statusItem = NSStatusBar.system.statusItem(withLength: 26)
    private let statusButton = StatusItemInteractionButton()
    private let menuPopover = NSPopover()
    private let volumeFeedbackPanel = NSPanel(
        contentRect: .zero,
        styleMask: [.borderless, .nonactivatingPanel],
        backing: .buffered,
        defer: false
    )
    private var volumePopoverDismissTimer: Timer?
    private var volumeStateObservation: AnyCancellable?
    private var outsideClickMonitor: Any?
    private var resignActiveObserver: NSObjectProtocol?

    override init() {
        super.init()
        configureStatusItem()
        observeOutputVolume()
        configureMenuPopover()
        configureVolumeFeedbackPanel()
    }

    private func configureStatusItem() {
        statusButton.frame = NSRect(origin: .zero, size: NSSize(width: statusItem.length, height: NSStatusItem.squareLength))
        statusButton.imagePosition = .imageOnly
        statusButton.isBordered = false
        statusButton.toolTip = "AudioSwitch"
        updateStatusIcon()
        statusButton.onClick = { [weak self] in
            self?.toggleMenuPopover()
        }
        statusButton.onScroll = { [weak self] steps in
            self?.adjustVolume(by: Float(steps) * 0.02)
        }
        statusButton.onHoverChanged = { [weak self] isHovered in
            self?.updateStatusIcon()
        }
        statusItem.view = statusButton
        statusItem.autosaveName = "com.vigor.AudioSwitch.status-item"
        statusItem.isVisible = true
    }

    private func observeOutputVolume() {
        volumeStateObservation = audioDeviceService.$outputVolumeState.sink { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.updateStatusIcon()
            }
        }
    }

    private func updateStatusIcon() {
        let state = audioDeviceService.outputVolumeState
        let level = StatusVolumeIconLevel(volume: state.volume, isMuted: state.isMuted)
        statusButton.image = StatusVolumeIconRenderer.image(
            for: level,
            isHighlighted: statusButton.isHovered
        )
    }

    private func configureMenuPopover() {
        menuPopover.behavior = .transient
        menuPopover.delegate = self
    }

    private func configureVolumeFeedbackPanel() {
        volumeFeedbackPanel.isOpaque = false
        volumeFeedbackPanel.backgroundColor = .clear
        volumeFeedbackPanel.hasShadow = false
        volumeFeedbackPanel.level = .statusBar
        volumeFeedbackPanel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        volumeFeedbackPanel.ignoresMouseEvents = true
    }

    private func toggleMenuPopover() {
        dismissVolumePopover()
        if menuPopover.isShown {
            menuPopover.performClose(nil)
            return
        }
        audioDeviceService.refresh()
        let layout = menuLayout()
        menuPopover.contentViewController = NSHostingController(
            rootView: AudioSwitchMenuView(
                audioDeviceService: audioDeviceService,
                menuWidth: layout.width,
                maximumDeviceListHeight: layout.maximumDeviceListHeight
            )
        )
        menuPopover.show(relativeTo: statusButton.bounds, of: statusButton, preferredEdge: .minY)
        DispatchQueue.main.async { [weak self] in
            self?.constrainMenuPopoverToVisibleFrame()
        }
        beginMenuDismissObservation()
    }

    private func menuLayout() -> MenuLayout {
        let visibleFrame = statusScreen?.visibleFrame ?? NSScreen.main?.visibleFrame ?? .zero
        return MenuLayout(
            width: min(360, max(280, visibleFrame.width - 16)),
            maximumDeviceListHeight: min(460, max(180, visibleFrame.height - 230))
        )
    }

    private var statusScreen: NSScreen? {
        let statusButtonFrame = statusButton.window?.convertToScreen(
            statusButton.convert(statusButton.bounds, to: nil)
        )
        return statusButtonFrame.flatMap { buttonFrame in
            NSScreen.screens.first { $0.frame.intersects(buttonFrame) }
        } ?? NSScreen.main
    }

    private func constrainMenuPopoverToVisibleFrame() {
        guard let visibleFrame = statusScreen?.visibleFrame,
              let window = menuPopover.contentViewController?.view.window
        else {
            return
        }
        var frame = window.frame
        let horizontalMargin: CGFloat = 8
        let verticalMargin: CGFloat = 8
        frame.origin.x = min(
            max(frame.origin.x, visibleFrame.minX + horizontalMargin),
            visibleFrame.maxX - frame.width - horizontalMargin
        )
        frame.origin.y = min(
            max(frame.origin.y, visibleFrame.minY + verticalMargin),
            visibleFrame.maxY - frame.height - verticalMargin
        )
        window.setFrameOrigin(frame.origin)
    }

    private func adjustVolume(by delta: Float) {
        guard delta != 0 else { return }
        audioDeviceService.adjustOutputVolume(by: delta)
        guard !menuPopover.isShown else { return }
        showVolumePopover()
    }

    private func showVolumePopover() {
        volumeFeedbackPanel.contentViewController = NSHostingController(
            rootView: VolumeFeedbackView(
                volumeState: audioDeviceService.outputVolumeState,
                errorMessage: audioDeviceService.errorMessage
            )
        )
        let panelSize = NSSize(width: 152, height: 44)
        volumeFeedbackPanel.setContentSize(panelSize)
        positionVolumeFeedbackPanel(with: panelSize)
        volumeFeedbackPanel.orderFrontRegardless()
        volumePopoverDismissTimer?.invalidate()
        volumePopoverDismissTimer = Timer.scheduledTimer(withTimeInterval: 1.2, repeats: false) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.dismissVolumePopover()
            }
        }
    }

    private func dismissVolumePopover() {
        volumePopoverDismissTimer?.invalidate()
        volumePopoverDismissTimer = nil
        if volumeFeedbackPanel.isVisible {
            volumeFeedbackPanel.orderOut(nil)
        }
    }

    private func positionVolumeFeedbackPanel(with panelSize: NSSize) {
        let statusButtonFrame = statusButton.window?.convertToScreen(
            statusButton.convert(statusButton.bounds, to: nil)
        )
        let screen = statusScreen
        guard let screen else { return }

        let visibleFrame = screen.visibleFrame
        let buttonMidX = statusButtonFrame?.midX ?? visibleFrame.midX
        let originX = min(
            max(buttonMidX - panelSize.width / 2, visibleFrame.minX + 8),
            visibleFrame.maxX - panelSize.width - 8
        )
        let originY = (statusButtonFrame?.minY ?? visibleFrame.maxY) - panelSize.height - 6
        volumeFeedbackPanel.setFrameOrigin(NSPoint(x: originX, y: originY))
    }

    private func beginMenuDismissObservation() {
        endMenuDismissObservation()
        outsideClickMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.closeMenuIfClickIsOutside()
            }
        }
        resignActiveObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didResignActiveNotification,
            object: NSApplication.shared,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.menuPopover.performClose(nil)
            }
        }
    }

    private func closeMenuIfClickIsOutside() {
        guard menuPopover.isShown else { return }
        let location = NSEvent.mouseLocation
        let statusButtonFrame = statusButton.window?.convertToScreen(
            statusButton.convert(statusButton.bounds, to: nil)
        ) ?? .zero
        let popoverFrame = menuPopover.contentViewController?.view.window?.frame ?? .zero
        guard !statusButtonFrame.contains(location), !popoverFrame.contains(location) else {
            return
        }
        menuPopover.performClose(nil)
    }

    private func endMenuDismissObservation() {
        if let outsideClickMonitor {
            NSEvent.removeMonitor(outsideClickMonitor)
            self.outsideClickMonitor = nil
        }
        if let resignActiveObserver {
            NotificationCenter.default.removeObserver(resignActiveObserver)
            self.resignActiveObserver = nil
        }
    }

    func popoverDidClose(_ notification: Notification) {
        endMenuDismissObservation()
    }
}

private final class StatusItemInteractionButton: NSButton {
    var onClick: (() -> Void)?
    var onScroll: ((Int) -> Void)?
    var onHoverChanged: ((Bool) -> Void)?
    private var scrollStepAccumulator = VolumeScrollStepAccumulator()
    private var hoverTrackingArea: NSTrackingArea?
    private(set) var isHovered = false

    override func updateTrackingAreas() {
        if let hoverTrackingArea {
            removeTrackingArea(hoverTrackingArea)
        }
        let trackingArea = NSTrackingArea(
            rect: bounds,
            options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(trackingArea)
        hoverTrackingArea = trackingArea
        super.updateTrackingAreas()
    }

    override func mouseEntered(with event: NSEvent) {
        isHovered = true
        onHoverChanged?(true)
    }

    override func mouseExited(with event: NSEvent) {
        isHovered = false
        onHoverChanged?(false)
    }

    override func mouseDown(with event: NSEvent) {
        onClick?()
    }

    override func scrollWheel(with event: NSEvent) {
        let delta = event.hasPreciseScrollingDeltas
            ? -Double(event.scrollingDeltaY)
            : -Double(event.scrollingDeltaY)
        let steps = scrollStepAccumulator.consume(
            delta: delta,
            isPrecise: event.hasPreciseScrollingDeltas,
            isMomentum: event.momentumPhase != [],
            gestureEnded: event.phase.contains(.ended) || event.phase.contains(.cancelled)
        )
        guard steps != 0 else { return }
        onScroll?(steps)
    }
}

private enum StatusVolumeIconRenderer {
    static func image(
        for level: StatusVolumeIconLevel,
        isHighlighted: Bool
    ) -> NSImage {
        let size = NSSize(width: 24, height: 18)
        let image = NSImage(size: size, flipped: false) { _ in
            let color = isHighlighted ? NSColor.white : NSColor.black
            color.setFill()
            color.setStroke()
            let visibleArcCount = level.solidArcCount + level.ghostArcCount
            let horizontalOffset: CGFloat
            if visibleArcCount > 0 {
                let contentWidth = 7 + waveSpecs[visibleArcCount - 1].radius
                horizontalOffset = (size.width - contentWidth) / 2 - 4
            } else {
                horizontalOffset = 0
            }

            let speaker = NSBezierPath()
            speaker.move(to: NSPoint(x: 4 + horizontalOffset, y: 6))
            speaker.line(to: NSPoint(x: 7 + horizontalOffset, y: 6))
            speaker.line(to: NSPoint(x: 11 + horizontalOffset, y: 2))
            speaker.line(to: NSPoint(x: 11 + horizontalOffset, y: 16))
            speaker.line(to: NSPoint(x: 7 + horizontalOffset, y: 12))
            speaker.line(to: NSPoint(x: 4 + horizontalOffset, y: 12))
            speaker.close()
            speaker.fill()

            if level == .muted {
                let slash = NSBezierPath()
                slash.move(to: NSPoint(x: 13, y: 5))
                slash.line(to: NSPoint(x: 18.5, y: 13.5))
                slash.lineWidth = isHighlighted ? 1.85 : 1.45
                slash.lineCapStyle = .round
                slash.stroke()
                return true
            }

            for (index, waveSpec) in waveSpecs.prefix(visibleArcCount).enumerated() {
                let wave = NSBezierPath()
                wave.appendArc(
                    withCenter: NSPoint(x: 11 + horizontalOffset, y: 9),
                    radius: waveSpec.radius,
                    startAngle: waveSpec.startAngle,
                    endAngle: waveSpec.endAngle,
                    clockwise: false
                )
                wave.lineWidth = isHighlighted ? 1.6 : 1.3
                wave.lineCapStyle = .round
                wave.lineJoinStyle = .round
                (index < level.solidArcCount ? color : color.withAlphaComponent(0.42)).setStroke()
                wave.stroke()
            }
            return true
        }
        image.isTemplate = !isHighlighted
        return image
    }

    private static let waveSpecs = [
        WaveSpec(radius: 2.5, startAngle: -42, endAngle: 42),
        WaveSpec(radius: 5.9, startAngle: -42, endAngle: 42),
        WaveSpec(radius: 9.3, startAngle: -42, endAngle: 42),
    ]

    private struct WaveSpec {
        let radius: CGFloat
        let startAngle: CGFloat
        let endAngle: CGFloat
    }
}

private struct MenuLayout {
    let width: CGFloat
    let maximumDeviceListHeight: CGFloat
}

private struct VolumeFeedbackView: View {
    let volumeState: OutputVolumeState
    let errorMessage: String?
    @Environment(\.colorScheme) private var colorScheme

    private var primaryForeground: Color {
        colorScheme == .dark ? .white : .black
    }

    private var secondaryForeground: Color {
        primaryForeground.opacity(colorScheme == .dark ? 0.72 : 0.66)
    }

    var body: some View {
        Group {
            if let errorMessage {
                Label(errorMessage, systemImage: "exclamationmark.triangle.fill")
                    .font(.caption)
                    .foregroundStyle(primaryForeground)
                    .fixedSize(horizontal: false, vertical: true)
            } else if let volume = volumeState.volume {
                HStack(spacing: 7) {
                    Image(systemName: volumeState.isMuted == true ? "speaker.slash.fill" : "speaker.wave.2.fill")
                        .font(.body)
                    Text(volumeState.isMuted == true ? "静音" : "\(Int((volume * 100).rounded()))%")
                        .font(.body.monospacedDigit().weight(.semibold))
                    Capsule()
                        .fill(primaryForeground.opacity(0.16))
                        .frame(width: 54, height: 5)
                        .overlay(alignment: .leading) {
                            Capsule()
                                .fill(primaryForeground.opacity(0.8))
                                .frame(width: max(5, 54 * CGFloat(volume)), height: 5)
                        }
                }
            } else {
                Label("当前输出设备不支持音量调节", systemImage: "speaker.slash")
                    .font(.caption)
                    .foregroundStyle(secondaryForeground)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.horizontal, 11)
        .frame(width: 152, height: 44)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 11, style: .continuous))
        .foregroundStyle(primaryForeground)
        .shadow(color: .black.opacity(0.18), radius: 7, y: 3)
    }
}
