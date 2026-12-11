import MarqueeCore
import SwiftUI

extension Theme {
    /// The remote's own fill: the opaque sheet colour over the canvas (DESIGN §6, L4). The Home button and the
    /// sheet that zooms out of it share it, so the one becomes the other without a change of colour.
    var remotePanel: Color { roles.sheet.over(roles.canvas).color }
}

/// The LumaTV remote's sheet: the face, and the pages that open over it, at the sheet's full height. It
/// zooms out of the Home button like Settings does; a swipe down or Close puts it away.
struct RemoteSheet: View {
    @Environment(AppSession.self) private var session
    @Environment(\.theme) private var theme
    @State private var stage = RemoteStage()

    var body: some View {
        GeometryReader { proxy in
            RemotePanel(size: proxy.size)
        }
        .presentationBackground(theme.remotePanel)
        .environment(stage)
        .task {
            // After the sheet has come up: taking the audio session for the volume buttons holds the main
            // thread, which showed as dropped frames while the panel was opening.
            try? await Task.sleep(for: .milliseconds(600))
            stage.settled = true
        }
    }
}
