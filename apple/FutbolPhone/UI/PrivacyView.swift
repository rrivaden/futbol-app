import SwiftUI
/// Privacy text (plan D10; Android `PrivacyScreen.kt`): matches stay on the phone, no Health
/// access from the phone app, no internet access.
struct PrivacyView: View {
    var body: some View {
        ScrollView {
            Text(PhoneText.privacyText)
                .foregroundStyle(PhoneTheme.text)
                .padding()
                .accessibilityIdentifier("futbol.privacy.text")
        }
        .navigationTitle(PhoneText.privacy)
    }
}
