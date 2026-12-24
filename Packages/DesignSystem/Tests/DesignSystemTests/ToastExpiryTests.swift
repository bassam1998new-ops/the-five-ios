@testable import DesignSystem
import Testing

@MainActor
struct ToastExpiryTests {
    @Test func cancelledExpiryDoesNotDismissTheReplacement() async {
        var isPresented = true
        let oldExpiry = Task {
            await FiveToastExpiry.dismiss(after: .seconds(60)) {
                isPresented = false
            }
        }
        oldExpiry.cancel()
        await oldExpiry.value
        #expect(isPresented)

        await FiveToastExpiry.dismiss(after: .zero) {
            isPresented = false
        }
        #expect(!isPresented)
    }
}
