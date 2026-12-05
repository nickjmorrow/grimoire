import SharedUI
import Testing
@testable import GrimoireUI

@Suite struct AppSetupTests {
    @Test func launchMakesGrimoireSharedUIsDefaultTheme() {
        AppSetup.configure()
        #expect(SharedTheme.appDefault.name == SharedTheme.grimoire.name)
    }
}
