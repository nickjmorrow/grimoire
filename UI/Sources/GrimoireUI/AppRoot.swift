import GrimoireCore
import SharedUI
import SwiftUI

/// What each app does once at launch, before any view draws. Call it from the `App`'s `init()`.
public enum AppSetup {
    /// SharedUI draws its default theme wherever the window's `.sharedTheme` doesn't reach (a menu, a popover, a new
    /// window on some platforms); make that Grimoire's rather than Midnight Sun's.
    public static func configure() { SharedTheme.appDefault = .grimoire }
}

public struct AppRoot: View {
    @State private var store: GraphStore?
    @State private var failure: String?
    let graphFolder: URL

    public init(graphFolder: URL) { self.graphFolder = graphFolder }

    public var body: some View {
        Group {
            if let store { RootView(store: store).focusedSceneValue(\.graphStore, store) }
            else if let failure { Text("Can't open the graph at \(graphFolder.path)\n\(failure)").padding(40) }
            else { Color.clear }
        }
        .task {
            guard store == nil else { return }
            do { store = GraphStore(graph: try Graph(folder: graphFolder, device: "mac-app")) }
            catch { failure = "\(error)" }
        }
    }
}
