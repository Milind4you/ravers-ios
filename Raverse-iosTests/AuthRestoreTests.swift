import Foundation
import Testing
@testable import Ravers_ios

struct AuthRestoreTests {
    /// Opening the app with no signal must not ask a signed-in person to sign in again.
    @Test(arguments: [URLError.Code.notConnectedToInternet, .networkConnectionLost, .timedOut, .cannotFindHost,
                      .cannotConnectToHost, .dnsLookupFailed, .dataNotAllowed, .internationalRoamingOff])
    func noSignalKeepsASavedSignIn(code: URLError.Code) {
        let id = UUID()
        #expect(AuthService.restored(userID: id, saveError: URLError(code)) == .signedIn(userID: id))
    }

    @Test func anyOtherSaveErrorStillShows() {
        struct Refused: LocalizedError { var errorDescription: String? { "Refused" } }
        #expect(AuthService.restored(userID: UUID(), saveError: Refused()) == .failed(message: "Refused"))
        let badCertificate = URLError(.serverCertificateUntrusted)
        #expect(AuthService.restored(userID: UUID(), saveError: badCertificate) == .failed(message: badCertificate.localizedDescription))
    }
}
