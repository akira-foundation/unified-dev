import SwiftUI
import Core

struct AcknowledgementsView: View {
    private struct Thanked: Identifiable {
        let package: Acknowledgement
        let licence: [LicenceBlock]

        var id: String { package.name }
    }

    private let thanked: [Thanked]

    init(thanked: [Acknowledgement]) {
        self.thanked = thanked.map { Thanked(package: $0, licence: $0.licenceBlocks) }
    }

    var body: some View {
        if thanked.isEmpty {
            ContentUnavailableView(
                "No Acknowledgements",
                systemImage: "doc.text",
                description: Text("This build was assembled without the licences of the packages it uses.")
            )
        } else {
            Form {
                ForEach(thanked) { entry in
                    let package = entry.package
                    Section(package.name) {
                        if let version = package.version {
                            LabeledContent("Version", value: version)
                        }
                        if let page = package.page {
                            LabeledContent("Source") {
                                Link((page.host() ?? "") + page.path(), destination: page)
                            }
                        }
                        if !entry.licence.isEmpty {
                            AcknowledgementLicenceText(blocks: entry.licence)
                        }
                    }
                }
            }
            .formStyle(.grouped)
            .textSelection(.enabled)
        }
    }
}

private struct AcknowledgementLicenceText: View {
    let blocks: [LicenceBlock]

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(Array(blocks.enumerated()), id: \.offset) { _, block in
                row(block)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder
    private func row(_ block: LicenceBlock) -> some View {
        switch block {
        case .heading(let level, let text):
            Text(text)
                .font(level <= 2 ? Font.headline : Font.subheadline.weight(.semibold))
                .accessibilityAddTraits(.isHeader)
        case .paragraph(let text):
            Text(text)
                .font(.callout)
        case .item(let text):
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(verbatim: "\u{2022}")
                    .accessibilityHidden(true)
                Text(text)
            }
            .font(.callout)
        }
    }
}
