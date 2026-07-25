//
//  AdBanner.swift
//  fit numbers
//
//  The banner that funds the app, and the consent flow that has to come with
//  it. iOS only — the Google Mobile Ads SDK does not build for macOS or
//  visionOS, so every reference here is behind `os(iOS)` and the framework is
//  linked with a platform filter.
//
//  Note what shipping this changes: Fit Numbers is no longer a fully offline
//  app. The ad SDK contacts Google's servers and collects device and ad-
//  interaction data. The Settings copy and PrivacyInfo.xcprivacy were updated
//  in the same change — an app that says "no data is collected" while serving
//  ads is lying to its users and will not survive review.
//

import SwiftUI

enum AdUnit {
    /// Release inventory. Google's own test unit is used in debug builds so
    /// development traffic never counts as an impression, which is a policy
    /// violation as well as bad data.
    static var banner: String {
        #if DEBUG
        return "ca-app-pub-3940256099942544/2934735716"   // Google's sample banner
        #else
        return "ca-app-pub-1266417069170845/2207422551"
        #endif
    }
}

#if os(iOS)

import GoogleMobileAds
import UserMessagingPlatform

/// Starts the ad stack once per launch: ask for consent first, then start the
/// SDK. Doing it in that order is what keeps the app compliant in regions
/// where consent is required.
@MainActor
final class AdConsent {
    static let shared = AdConsent()
    private var started = false

    private init() {}

    func startIfNeeded() {
        guard !started else { return }
        started = true

        let parameters = RequestParameters()
        ConsentInformation.shared.requestConsentInfoUpdate(with: parameters) { error in
            guard error == nil else {
                // Consent could not be refreshed (usually offline). Start the
                // SDK anyway; it will serve non-personalised ads.
                Task { @MainActor in Self.shared.startAds() }
                return
            }
            ConsentForm.loadAndPresentIfRequired(from: nil) { _ in
                Task { @MainActor in Self.shared.startAds() }
            }
        }
    }

    private func startAds() {
        MobileAds.shared.start(completionHandler: nil)
    }

    /// Lets the user revisit their choice from Settings, which is a GDPR
    /// requirement wherever the consent form was shown in the first place.
    func presentPrivacyOptions() async {
        await withCheckedContinuation { continuation in
            ConsentForm.presentPrivacyOptionsForm(from: nil) { _ in
                continuation.resume()
            }
        }
    }
}

/// A bottom banner sized to the width it is given. Adaptive rather than a
/// fixed 320×50 so it looks deliberate on every device.
struct AdBanner: UIViewRepresentable {
    let width: CGFloat

    func makeUIView(context: Context) -> BannerView {
        let view = BannerView(adSize: largeAnchoredAdaptiveBanner(width: width))
        view.adUnitID = AdUnit.banner
        view.rootViewController = Self.rootViewController
        view.load(Request())
        return view
    }

    func updateUIView(_ view: BannerView, context: Context) {
        let size = largeAnchoredAdaptiveBanner(width: width)
        if view.adSize.size != size.size {
            view.adSize = size
        }
    }

    static var rootViewController: UIViewController? {
        UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .flatMap(\.windows)
            .first { $0.isKeyWindow }?
            .rootViewController
    }
}

/// Reserves the banner's height below the content so an ad loading in never
/// shoves the list around.
///
/// The height comes from the ad size itself rather than a hardcoded 50pt:
/// an adaptive banner is taller than the legacy fixed size, and guessing
/// clips the creative.
struct AdBannerBar: View {
    @State private var size: CGSize = .zero

    var body: some View {
        Color.clear
            .frame(height: max(size.height, 1))
            .overlay {
                if size.width > 0 {
                    AdBanner(width: size.width)
                        .frame(width: size.width, height: size.height)
                }
            }
            .background(.bar)
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width in
                guard width > 0 else { return }
                size = largeAnchoredAdaptiveBanner(width: width).size
            }
            .accessibilityLabel("Advertisement")
    }
}

#else

/// Ads are iOS-only; everywhere else this is nothing at all.
struct AdBannerBar: View {
    var body: some View { EmptyView() }
}

#endif

extension View {
    /// Puts the banner below the content and gives it real layout space.
    ///
    /// Stacked rather than a safe-area inset: the inset is applied outside the
    /// navigation stack, so the List inside never receives the bottom inset
    /// and its last rows end up hidden behind the ad with no way to scroll to
    /// them. A VStack costs the height honestly instead.
    func withAdBanner() -> some View {
        VStack(spacing: 0) {
            self
            AdBannerBar()
        }
    }
}
