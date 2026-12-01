import Accessibility
import SwiftUI
import DesignSystem
import Core

struct DonateSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.studioPalette) private var palette
    @State private var selectedID = DonationConfig.wallets.first?.id ?? ""
    @State private var copiedID: String?

    var body: some View {
        VStack(alignment: .leading, spacing: StudioSpace.md) {
            StudioSectionHeader(
                "Support the project",
                subtitle: "If you enjoy Instagram AI Studio, you can support its development."
            )

            Text("“A well-fed employer will never understand a hungry developer.” 🥺")
                .font(StudioType.body.weight(.medium))
                .foregroundStyle(palette.textSecondary)
                .accessibilityLabel("A well-fed employer will never understand a hungry developer.")

            Divider()

            Picker("Network", selection: $selectedID) {
                ForEach(DonationConfig.wallets) { wallet in
                    Text("\(wallet.name) · \(wallet.network)").tag(wallet.id)
                }
            }
            .pickerStyle(.menu)
            .onChange(of: selectedID) { _, _ in copiedID = nil }

            ScrollView {
                if let wallet = DonationConfig.wallet(id: selectedID) {
                    walletDetails(wallet)
                }
            }
            .frame(maxHeight: 282)

            Divider()

            HStack(alignment: .center, spacing: StudioSpace.sm) {
                Text("Donations are optional.")
                    .font(StudioType.caption)
                    .foregroundStyle(palette.textSecondary)
                Spacer()
                StudioToolbarButton("Done", isPrimary: true) { dismiss() }
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(StudioSpace.lg)
        .frame(minWidth: 420, idealWidth: 530, maxWidth: 580)
        .studioGlassSurface(.sidebar, cornerRadius: 0)
        .studioPaletteEnvironment()
    }

    private func walletDetails(_ wallet: DonationConfig.Wallet) -> some View {
        let valid = DonationConfig.validate(wallet)
        return VStack(alignment: .leading, spacing: StudioSpace.sm) {
            StudioInlineStatus(wallet.networkWarning, kind: .warning)
                .fixedSize(horizontal: false, vertical: true)

            HStack(alignment: .top, spacing: StudioSpace.md) {
                QRCodeImage(payload: wallet.address, dimension: 132)
                    .padding(StudioSpace.xs)
                    .background(.white, in: RoundedRectangle(cornerRadius: StudioRadius.control))
                    .accessibilityLabel("QR code for \(wallet.name) address on \(wallet.network)")

                VStack(alignment: .leading, spacing: StudioSpace.xs) {
                    StudioSectionLabel("Wallet address")
                    Text(wallet.address)
                        .font(StudioType.mono)
                        .foregroundStyle(palette.textPrimary)
                        .textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)

                    StudioToolbarButton(
                        copiedID == wallet.id ? "Copied" : "Copy address",
                        systemImage: copiedID == wallet.id ? "checkmark" : "doc.on.doc",
                        isEnabled: valid
                    ) {
                        copy(wallet)
                    }
                    if !valid {
                        StudioInlineStatus("Address mismatch", kind: .danger)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .padding(StudioSpace.md)
        .frame(maxWidth: .infinity, alignment: .leading)
        .studioGlassSurface(.emphasized)
    }

    private func copy(_ wallet: DonationConfig.Wallet) {
        guard DonationClipboard.copyAddress(wallet) else { return }
        copiedID = wallet.id
        AccessibilityNotification.Announcement("Address copied").post()
    }
}
