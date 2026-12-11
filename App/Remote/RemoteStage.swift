import SwiftUI

/// What the remote's sheet is doing at this moment, as against what was chosen: the chosen layout lives in
/// `TVRemote`, and nothing here is saved. Made with each opening.
@MainActor @Observable
final class RemoteStage {
    var editing = false
    /// The sheet has finished opening.
    var settled = false
    /// The pages that are open over the face.
    var path: [RemotePage] = []
    /// The keyboard page came up because the TV opened a text field, so it leaves when the field does.
    var keyboardFollowsTV = false

    /// Opens or closes the keyboard page. `followingTV` marks one the TV's own text field asked for.
    func showKeyboard(_ shown: Bool, followingTV: Bool) {
        keyboardFollowsTV = shown && followingTV
        if shown {
            if path.last != .keyboard { path.append(.keyboard) }
        } else {
            path.removeAll { $0 == .keyboard }
        }
    }
}
