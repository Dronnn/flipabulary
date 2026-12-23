import Foundation
import UIKit

typealias HapticImpact = UIImpactFeedbackGenerator.FeedbackStyle
typealias HapticNotification = UINotificationFeedbackGenerator.FeedbackType

@MainActor
protocol HapticEngine: AnyObject {
    func selectionChanged()
    func impactOccurred(_ style: HapticImpact, intensity: CGFloat)
    func notificationOccurred(_ type: HapticNotification)
}

@MainActor
final class SystemHapticEngine: HapticEngine {
    private let selectionGenerator = UISelectionFeedbackGenerator()
    private let notificationGenerator = UINotificationFeedbackGenerator()
    private let impactGenerators = Dictionary(uniqueKeysWithValues: [HapticImpact.light, .medium, .rigid].map {
        ($0, UIImpactFeedbackGenerator(style: $0))
    })

    func selectionChanged() {
        selectionGenerator.prepare()
        selectionGenerator.selectionChanged()
    }

    func impactOccurred(_ style: HapticImpact, intensity: CGFloat) {
        let generator = impactGenerators[style] ?? UIImpactFeedbackGenerator(style: style)
        generator.prepare()
        generator.impactOccurred(intensity: intensity)
    }

    func notificationOccurred(_ type: HapticNotification) {
        notificationGenerator.prepare()
        notificationGenerator.notificationOccurred(type)
    }
}

@MainActor
final class HapticsService {
    private let preferences: PreferencesStore
    private let engine: HapticEngine

    init(preferences: PreferencesStore, engine: HapticEngine? = nil) {
        self.preferences = preferences
        self.engine = engine ?? SystemHapticEngine()
    }

    var isEnabled: Bool {
        preferences.preferences.hapticsEnabled
    }

    func selection() {
        guard isEnabled else { return }
        engine.selectionChanged()
    }

    func impact(_ style: HapticImpact = .light, intensity: CGFloat = 1) {
        guard isEnabled else { return }
        engine.impactOccurred(style, intensity: intensity)
    }

    func success() { notification(.success) }
    func warning() { notification(.warning) }
    func error() { notification(.error) }

    private func notification(_ type: HapticNotification) {
        guard isEnabled else { return }
        engine.notificationOccurred(type)
    }
}
