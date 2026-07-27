import AppKit
import AudioSwitchCore
import SwiftUI

struct VolumeSlider: NSViewRepresentable {
    @Binding var value: Double
    let isEnabled: Bool
    let onScroll: (Int) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(self)
    }

    func makeNSView(context: Context) -> ScrollWheelSlider {
        let slider = ScrollWheelSlider(value: value, minValue: 0, maxValue: 1, target: context.coordinator, action: #selector(Coordinator.valueChanged))
        slider.isContinuous = true
        slider.onScroll = onScroll
        slider.setAccessibilityLabel("输出音量")
        return slider
    }

    func updateNSView(_ slider: ScrollWheelSlider, context: Context) {
        if slider.doubleValue != value {
            slider.doubleValue = value
        }
        slider.isEnabled = isEnabled
        slider.onScroll = onScroll
    }

    @MainActor
    final class Coordinator: NSObject {
        private let parent: VolumeSlider

        init(_ parent: VolumeSlider) {
            self.parent = parent
        }

        @objc func valueChanged(_ sender: NSSlider) {
            parent.value = sender.doubleValue
        }
    }
}

final class ScrollWheelSlider: NSSlider {
    var onScroll: ((Int) -> Void)?
    private var scrollStepAccumulator = VolumeScrollStepAccumulator()

    override func scrollWheel(with event: NSEvent) {
        let delta = event.hasPreciseScrollingDeltas
            ? -Double(event.scrollingDeltaY)
            : Double(event.scrollingDeltaY)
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
