import SwiftUI

/// The server's rule for an Indian mobile number: spaces, dashes and a leading +91 or 0 are dropped, and
/// exactly 10 digits must remain. Nil when they don't.
nonisolated func normalizePhone(_ input: String) -> String? {
    var s = input.filter { $0 != " " && $0 != "-" }
    if s.hasPrefix("+91") { s.removeFirst(3) } else if s.hasPrefix("0") { s.removeFirst() }
    return s.count == 10 && s.allSatisfy { ("0"..."9").contains($0) } ? s : nil
}

/// Asks for the mobile number the payment partner needs (Android PhonePrompt.kt). Shown only after the
/// server answers PHONE_REQUIRED; `onSubmit` gets the 10 digits.
private struct PhonePrompt: ViewModifier {
    @Binding var isPresented: Bool
    let onSubmit: (String) -> Void
    @State private var text = ""

    private var phone: String? { normalizePhone(text) }
    private var invalid: Bool { !text.trimmingCharacters(in: .whitespaces).isEmpty && phone == nil }

    func body(content: Content) -> some View {
        content.overlay {
            if isPresented {
                ZStack {
                    Rv.scrim.ignoresSafeArea().onTapGesture(perform: close)
                    VStack(alignment: .leading, spacing: RvSpace.m) {
                        Text("Mobile number").rvStyle(RvType.titleL).foregroundStyle(Rv.text).accessibilityAddTraits(.isHeader)
                        Text("The payment partner needs a mobile number to take this payment.")
                            .rvStyle(RvType.body).foregroundStyle(Rv.textMuted).fixedSize(horizontal: false, vertical: true)
                        CheckoutField(title: "10-digit mobile number", text: $text, placeholder: "98765 43210",
                                      keyboard: .phonePad, error: invalid ? "Enter a 10-digit mobile number" : nil)
                            .textContentType(.telephoneNumber)
                        if !invalid {
                            Text("For payments. Saved to your profile.").rvStyle(RvType.bodyS).foregroundStyle(Rv.textDim)
                        }
                        VStack(spacing: RvSpace.s) {
                            RvButton("Continue", enabled: phone != nil, height: 48) {
                                guard let phone else { return }
                                close()
                                onSubmit(phone)
                            }
                            RvButton("Cancel", variant: .ghost, height: 48, action: close)
                        }
                        .padding(.top, RvSpace.s)
                    }
                    .padding(RvSpace.xl)
                    .background(RoundedRectangle(cornerRadius: RvRadius.l).fill(Rv.surface2))
                    .overlay(RoundedRectangle(cornerRadius: RvRadius.l).stroke(Rv.border))
                    .padding(.horizontal, RvSpace.xl)
                    .accessibilityAddTraits(.isModal)
                }
                .transition(.opacity)
            }
        }
        .animation(.easeOut(duration: 0.15), value: isPresented)
    }

    private func close() {
        text = ""
        isPresented = false
    }
}

extension View {
    func phonePrompt(_ isPresented: Binding<Bool>, onSubmit: @escaping (String) -> Void) -> some View {
        modifier(PhonePrompt(isPresented: isPresented, onSubmit: onSubmit))
    }
}
