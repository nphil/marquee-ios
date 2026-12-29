import SwiftUI

/// A settings row of a label and a text field as one target. At the accessibility text sizes the label stands over
/// its field, and a tap on the label or between the two brought no keyboard.
struct FieldRowStyle: LabeledContentStyle {
    func makeBody(configuration: Configuration) -> some View {
        FieldRow(configuration: configuration)
    }
}

private struct FieldRow: View {
    let configuration: LabeledContentStyleConfiguration
    @FocusState private var isTyping: Bool

    var body: some View {
        LabeledContent(configuration)
            .focused($isTyping)
            .contentShape(.rect)
            .onTapGesture { isTyping = true }
    }
}

extension LabeledContentStyle where Self == FieldRowStyle {
    static var field: FieldRowStyle { FieldRowStyle() }
}
