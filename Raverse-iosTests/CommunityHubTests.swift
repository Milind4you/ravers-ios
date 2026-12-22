import Testing
@testable import Ravers_ios

/// The three Community tiles, the same on Android (CommunityFeatureGrid).
struct CommunityHubTests {
    @Test func communityShowsTheSameThreeTilesAsAndroid() {
        #expect(CommunityFeature.all.map(\.title) == ["Extra Tickets", "Carpools", "Lost & Found"])
    }
}
