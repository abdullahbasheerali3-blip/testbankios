import SwiftUI

/// TEMPORARY placeholder. Phase 3 replaces this file with the real insurance suite.
struct InsuranceRoot: View {
    var onExit: () -> Void

    var body: some View {
        VStack(spacing: 16) {
            HStack {
                Button(action: onExit) {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundColor(Theme.primary)
                        .frame(width: 44, height: 44)
                }
                .accessibilityIdentifier("insurance_back")
                Spacer()
            }
            Spacer()
            Text("Insurance")
                .font(AppFont.headlineSmall)
                .foregroundColor(Theme.onSurface)
            Spacer()
        }
        .padding(16)
        .background(Theme.background.ignoresSafeArea())
    }
}
