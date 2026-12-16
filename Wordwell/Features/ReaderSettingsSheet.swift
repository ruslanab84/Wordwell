import SwiftUI
import WordwellDesign

/// Font size, line spacing and theme for the story reader; values persist through the reader's `@AppStorage`.
struct ReaderSettingsSheet: View {
    @Binding var fontScale: Double
    @Binding var lineSpacing: String
    @Binding var theme: String

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                Section("Text size") {
                    Slider(value: $fontScale, in: 0.85...1.5) {
                        Text("Text size")
                    } minimumValueLabel: {
                        Image(systemName: "textformat.size.smaller").accessibilityHidden(true)
                    } maximumValueLabel: {
                        Image(systemName: "textformat.size.larger").accessibilityHidden(true)
                    }
                }
                Section("Line spacing") {
                    Picker("Line spacing", selection: $lineSpacing) {
                        Text("Compact").tag("compact")
                        Text("Regular").tag("regular")
                        Text("Relaxed").tag("relaxed")
                    }
                    .pickerStyle(.segmented)
                }
                Section("Theme") {
                    Picker("Theme", selection: $theme) {
                        Text("System").tag("system")
                        Text("Light").tag("light")
                        Text("Dark").tag("dark")
                    }
                    .pickerStyle(.segmented)
                }
            }
            .font(WordwellType.body)
            .scrollContentBackground(.hidden)
            .background(WordwellColor.paper)
            .tint(WordwellColor.ink)
            .navigationTitle("Reader settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
        }
    }
}
