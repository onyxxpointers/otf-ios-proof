import SwiftUI
import UIKit
import os

struct IconPicker: View {
    @Environment(\.dismiss) private var dismiss
    @State private var current = UIApplication.shared.alternateIconName
    @State private var problem: String?
    private let primary = IconChoice.primaryName(info: Bundle.main.infoDictionary ?? [:])

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 96))], spacing: 20) {
                    ForEach(IconChoice.all) { choice in
                        Button { pick(choice) } label: {
                            VStack {
                                Image(choice.preview).resizable().frame(width: 84, height: 84)
                                    .clipShape(RoundedRectangle(cornerRadius: 19, style: .continuous))
                                    .overlay(RoundedRectangle(cornerRadius: 19, style: .continuous)
                                        .stroke(Color.accentColor, lineWidth: current == choice.alternateName(primary: primary) ? 4 : 0))
                                Text(choice.label).font(.footnote).lineLimit(1).minimumScaleFactor(0.8)
                            }
                        }
                        .accessibilityLabel(choice.label)
                    }
                }
                .padding()
                Text("Current: \(IconChoice.label(alternate: current, primary: primary))").font(.footnote).foregroundStyle(.secondary)
                if let problem { Text(problem).font(.footnote).foregroundStyle(.red) }
            }
            .navigationTitle("App icon")
            .toolbar { Button("Done") { dismiss() } }
        }
    }

    private func pick(_ choice: IconChoice) {
        let name = choice.alternateName(primary: primary)
        guard name != UIApplication.shared.alternateIconName else { return }
        UIApplication.shared.setAlternateIconName(name) { error in
            if let error {
                Logger(subsystem: "app.otf.proof", category: "icons").error("icon change failed: \(String(describing: error), privacy: .public)")
            }
            Task { @MainActor in
                problem = error.map { "The icon did not change: \($0.localizedDescription)" }
                current = UIApplication.shared.alternateIconName
            }
        }
    }
}
