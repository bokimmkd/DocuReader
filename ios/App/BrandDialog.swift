import SwiftUI

struct BrandDialog<Content: View>: View {
    let title: String
    let cancel: () -> Void
    @ViewBuilder let content: Content

    private var card: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                Image("Header").resizable().scaledToFit().padding(5)
                    .frame(width: 42, height: 42).background(Color.blue.opacity(0.08), in: RoundedRectangle(cornerRadius: 10))
                VStack(alignment: .leading, spacing: 2) {
                    Text("W Reader").font(.caption.bold()).foregroundStyle(.blue)
                    Text(title).font(.headline)
                }
                Spacer()
            }
            content
        }.frame(maxWidth: .infinity, alignment: .leading).padding(20)
    }

    var body: some View {
        ZStack {
            Color.black.opacity(0.44).ignoresSafeArea().onTapGesture(perform: cancel)
            ViewThatFits(in: .vertical) {
                card.fixedSize(horizontal: false, vertical: true)
                ScrollView { card }
            }
            .frame(maxWidth: 420)
            .background(Color(uiColor: .systemBackground), in: RoundedRectangle(cornerRadius: 20))
            .padding(.horizontal, 22).padding(.vertical, 10)
        }.accessibilityAddTraits(.isModal).accessibilityAction(.escape, cancel)
    }
}

struct PDFPasswordForm: View {
    let cancel: () -> Void
    let share: (String) -> Void
    @State private var password = ""
    @State private var confirm = ""

    var body: some View {
        BrandDialog(title: "Share with password", cancel: cancel) {
            Text("Creates a protected PDF copy. The original stays unchanged.").font(.subheadline)
            OutlinedDocumentField(title: "Password (6–64 characters)", symbol: "lock") {
                SecureField("Password", text: $password)
            }
            OutlinedDocumentField(title: "Confirm password", symbol: "lock") {
                SecureField("Confirm password", text: $confirm)
            }
            HStack {
                Spacer()
                Button("Cancel", action: cancel)
                Button { share(password) } label: { Label("Protect & share", systemImage: "lock") }
                    .buttonStyle(.borderedProminent).disabled(!(6...64).contains(password.count) || confirm != password)
            }
        }
    }
}
