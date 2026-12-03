import SwiftUI
import GoogleMobileAds
import UserMessagingPlatform

@MainActor final class ReaderAds:ObservableObject {
    static let shared = ReaderAds()
    @Published private(set) var ready = false
    private var requested = false

    func prepare() {
        if ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil { return }
        guard !requested else { return }
        requested = true
        ConsentInformation.shared.requestConsentInfoUpdate(with:RequestParameters()) { error in
            Task { @MainActor in
                if error == nil { try? await ConsentForm.loadAndPresentIfRequired(from:nil) }
                guard ConsentInformation.shared.canRequestAds else { return }
                _ = await MobileAds.shared.start()
                self.ready = true
            }
        }
    }
    func privacy() async throws {
        guard ConsentInformation.shared.privacyOptionsRequirementStatus == .required else {
            return
        }
        try await ConsentForm.presentPrivacyOptionsForm(from:nil)
        ready = ConsentInformation.shared.canRequestAds
    }
}

private struct TestBanner:UIViewRepresentable {
    var width:CGFloat
    var inline:Bool
    @Binding var height:CGFloat
    final class Observer:NSObject,BannerViewDelegate {
        var owner:TestBanner
        init(_ owner:TestBanner) { self.owner = owner }
        func bannerViewDidReceiveAd(_ bannerView:BannerView) { owner.height = bannerView.adSize.size.height }
        func bannerView(_ bannerView:BannerView,didFailToReceiveAdWithError error:Error) { owner.height = 0 }
    }
    func makeCoordinator() -> Observer { Observer(self) }
    func makeUIView(context:Context) -> BannerView {
        let size = inline ? adSizeFor(cgSize:CGSize(width:300,height:250)) : largeAnchoredAdaptiveBanner(width:width)
        let banner = BannerView(adSize:size)
        banner.adUnitID = inline ? "ca-app-pub-3940256099942544/2934735716" : "ca-app-pub-3940256099942544/2435281174"
        banner.delegate = context.coordinator
        banner.load(Request())
        return banner
    }
    func updateUIView(_ view:BannerView,context:Context) { context.coordinator.owner = self }
}
struct ReaderAdSlot:View {
    var inline = false
    @ObservedObject private var ads = ReaderAds.shared
    @State private var height:CGFloat = 0
    var body:some View {
        if ads.ready {
            GeometryReader { geo in
                let width = floor(geo.size.width)
                if width >= 300 {
                    TestBanner(width:width,inline:inline,height:$height).frame(width:inline ? 300 : width,height:max(1,height))
                        .frame(maxWidth:.infinity).id(width)
                }
            }.frame(height:height).clipped().accessibilityHidden(height == 0)
        }
    }
}
