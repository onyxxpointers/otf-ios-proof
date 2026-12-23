import SwiftUI
import UIKit

struct IconPicker: View {
    @Environment(\.dismiss) private var dismiss
    @State private var current = UIApplication.shared.alternateIconName
    @State private var problem: String?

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
                                        .stroke(Color.accentColor, lineWidth: current == choice.name ? 4 : 0))
                                Text(choice.label).font(.footnote)
                            }
                        }
                        .accessibilityLabel(choice.label)
                    }
                }
                .padding()
                Text("Current: \(IconChoice.label(for: current))").font(.footnote).foregroundStyle(.secondary)
                if let problem { Text(problem).font(.footnote).foregroundStyle(.red) }
            }
            .navigationTitle("App icon")
            .toolbar { Button("Done") { dismiss() } }
        }
    }

    private func pick(_ choice: IconChoice) {
        guard choice.name != UIApplication.shared.alternateIconName else { return }
        UIApplication.shared.setAlternateIconName(choice.name) { error in
            Task { @MainActor in
                problem = error.map { "The icon did not change: \($0.localizedDescription)" }
                current = UIApplication.shared.alternateIconName
            }
        }
    }
}
