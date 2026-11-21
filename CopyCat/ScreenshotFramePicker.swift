import SwiftUI

struct ScreenshotFramePicker: View {
    @ObservedObject var preferences: Preferences
    @State private var showingOptions = false

    var body: some View {
        Button {
            showingOptions.toggle()
        } label: {
            HStack(spacing: 6) {
                Image(systemName: "photo.on.rectangle")
                Text(preferences.screenshotFrameStyle.name)
                Image(systemName: "chevron.down").font(.system(size: 8, weight: .semibold))
            }
        }
        .buttonStyle(ActionButtonStyle())
        .fixedSize()
        .help("Choose a screenshot frame")
        .accessibilityLabel("Screenshot frame")
        .accessibilityValue(preferences.screenshotFrameStyle.name)
        .popover(isPresented: $showingOptions, arrowEdge: .bottom) {
            FrameOptions(preferences: preferences) { showingOptions = false }
        }
    }
}

private struct FrameOptions: View {
    @ObservedObject var preferences: Preferences
    let dismiss: () -> Void
    @State private var hovered: ScreenshotFrameStyle?
    @FocusState private var focused: ScreenshotFrameStyle?

    var body: some View {
        let preview = hovered ?? focused ?? preferences.screenshotFrameStyle
        HStack(spacing: 12) {
            VStack(spacing: 2) {
                ForEach(ScreenshotFrameStyle.allCases) { option in
                    let selected = option == preferences.screenshotFrameStyle
                    Button {
                        preferences.screenshotFrameStyle = option
                        dismiss()
                    } label: {
                        HStack(spacing: 8) {
                            Image(systemName: option.icon).frame(width: 16)
                            Text(option.name)
                            Spacer(minLength: 6)
                            if selected {
                                Image(systemName: "checkmark").foregroundStyle(Theme.orange)
                            }
                        }
                        .font(.system(size: 12, weight: selected ? .semibold : .regular))
                        .padding(.horizontal, 8)
                        .frame(height: 29)
                        .background(option == preview ? Theme.cream : .clear, in: RoundedRectangle(cornerRadius: 6))
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .focused($focused, equals: option)
                    .accessibilityAddTraits(selected ? .isSelected : [])
                    .onHover { inside in
                        if inside { hovered = option }
                        else if hovered == option { hovered = nil }
                    }
                    if option == .none { Divider().padding(.vertical, 2) }
                }
            }
            .frame(width: 138)
            ScreenshotFrameExample(frame: ScreenshotFrame(style: preview, padding: preferences.screenshotFramePadding,
                                                           shadow: preferences.screenshotFrameShadow))
                .frame(width: 230, height: 194)
        }
        .padding(10)
        .foregroundStyle(Theme.ink)
        .background(.white)
    }
}

struct ScreenshotFrameExample: View {
    let frame: ScreenshotFrame

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 8).fill(Theme.paper)
            if let example = ScreenshotFrame.exampleImage,
               let preview = frame.layout(for: CGSize(width: example.width, height: example.height), scale: 2)
                .render(example, title: "Project overview") {
                Image(decorative: preview, scale: 1)
                    .resizable()
                    .scaledToFit()
                    .overlay { Rectangle().strokeBorder(Theme.border.opacity(0.7), lineWidth: 0.5) }
                    .padding(12)
            }
        }
        .accessibilityHidden(true)
    }
}
