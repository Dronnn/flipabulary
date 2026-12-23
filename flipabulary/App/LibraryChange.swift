import SwiftData
import SwiftUI

extension View {
    /// After every save, here or in another window.
    func onLibraryChange(perform action: @escaping () -> Void) -> some View {
        onReceive(NotificationCenter.default.publisher(for: ModelContext.didSave)) { _ in action() }
    }
}
