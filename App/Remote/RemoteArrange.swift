import LumaRemoteKit
import MarqueeCore
import SwiftUI

/// Arranging the remote: the layout is outlined and each module can be hidden, and hidden modules come back from a
/// tray along the foot. The keys under all this are inert.
struct RemoteArrange: View {
    let size: CGSize
    let layout: RemoteLayout
    /// The modules that are off, to put back from the tray.
    let hidden: [RemoteModule]
    let tray: Bool

    @Environment(AppSession.self) private var session
    @Environment(RemoteStage.self) private var stage

    var body: some View {
        let remote = session.remote
        ZStack(alignment: .topLeading) {
            surface
            Outline(rect: layout.pad)
            ForEach(layout.strips, id: \.strip) { placement in
                ForEach(placement.moduleRects, id: \.module) { item in
                    Outline(rect: item.rect)
                    RemoveBadge(module: item.module, rect: item.rect) {
                        remote.setModules(remote.modules.subtracting([item.module]))
                    }
                }
            }
            if tray {
                ModuleTray(
                    hidden: hidden,
                    dropped: layout.dropped,
                    rect: CGRect(x: layout.area.minX, y: layout.area.maxY, width: layout.area.width, height: RemoteMetrics.tray)
                )
            }
        }
        .frame(width: size.width, height: size.height, alignment: .topLeading)
    }

    /// Takes the touches the keys would.
    private var surface: some View {
        Color.clear
            .contentShape(Rectangle())
            .accessibilityHidden(true)
    }
}

/// The header while arranging: start over, or finish.
struct RemoteEditHeader: View {
    let width: CGFloat

    @Environment(AppSession.self) private var session
    @Environment(RemoteStage.self) private var stage
    @Environment(RemoteModel.self) private var model

    var body: some View {
        HStack(spacing: Space.s2) {
            Spacer(minLength: 0)
            HeaderButton(symbol: "arrow.counterclockwise", label: "Reset layout") {
                model.feedback.click()
                session.remote.resetLayout()
            }
            .accessibilityIdentifier("remote.edit.reset")
            HeaderButton(symbol: "checkmark", label: "Done", look: .accent) {
                stage.editing = false
            }
            .accessibilityIdentifier("remote.edit.done")
            Spacer(minLength: 0)
        }
        .frame(width: width, height: RemoteMetrics.header)
    }
}

// MARK: Outlines and badges

/// The line around a module while arranging.
private struct Outline: View {
    let rect: CGRect

    @Environment(\.theme) private var theme

    var body: some View {
        RoundedRectangle(cornerRadius: Radius.control, style: .continuous)
            .strokeBorder(theme.accentText, lineWidth: 1.5)
            .placed(rect)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

/// The badge that hides a module: a 48 pt touch area around a 24 pt disc that sits in the module's corner.
private struct RemoveBadge: View {
    let module: RemoteModule
    let rect: CGRect
    let action: () -> Void

    @Environment(\.theme) private var theme

    var body: some View {
        Button(action: action) {
            Image(systemName: "xmark")
                .font(.system(size: Space.s4, weight: .bold))
                .foregroundStyle(theme.accentInk)
                .frame(width: Space.s6, height: Space.s6)
                .background(theme.accent, in: Circle())
                .frame(width: Size.target, height: Size.target)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .offset(x: rect.maxX - 38, y: rect.minY - 10)
        .accessibilityLabel("Hide \(module.label)")
        .accessibilityIdentifier("remote.hide.\(module.rawValue)")
    }
}

// MARK: Tray

/// Along the foot: the modules that are off, to put back, and any the screen is too small to hold (dimmed;
/// a tap drops them from the choice).
private struct ModuleTray: View {
    let hidden: [RemoteModule]
    let dropped: [RemoteModule]
    let rect: CGRect

    @Environment(AppSession.self) private var session

    var body: some View {
        let remote = session.remote
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: Space.s2) {
                ForEach(hidden, id: \.self) { module in
                    ModuleChip(label: module.label, dropped: false) {
                        remote.setModules(remote.modules.union([module]))
                    }
                }
                ForEach(dropped, id: \.self) { module in
                    ModuleChip(label: module.label, dropped: true) {
                        remote.setModules(remote.modules.subtracting([module]))
                    }
                }
            }
            .frame(height: rect.height)
        }
        .frame(width: rect.width, height: rect.height)
        .offset(x: rect.minX, y: rect.minY)
    }
}

private struct ModuleChip: View {
    let label: String
    let dropped: Bool
    let action: () -> Void

    @Environment(\.theme) private var theme

    var body: some View {
        Button(action: action) {
            HStack(spacing: Space.s1) {
                if !dropped {
                    Image(systemName: "plus")
                        .font(.system(size: Space.s4, weight: .semibold))
                        .foregroundStyle(theme.accentText)
                }
                Text(label)
                    .textRole(.label)
                    .foregroundStyle(theme.ink)
                    .lineLimit(1)
            }
            .padding(.horizontal, Space.s3)
            .frame(height: Size.target)
            .background(theme.glassRaised, in: Capsule())
            .overlay(Capsule().strokeBorder(theme.edge, lineWidth: 1))
            .contentShape(Capsule())
            .opacity(dropped ? 0.5 : 1)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(dropped ? "Drop \(label)" : "Show \(label)")
    }
}
