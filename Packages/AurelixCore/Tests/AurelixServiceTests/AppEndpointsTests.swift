import AurelixService
import AurelixShared
import MihomoCore
import XCTest

final class AppEndpointsTests: XCTestCase {
    func testDefaultEndpointDerivation() {
        let emptyEnv: [String: String] = [:]

        XCTAssertEqual(
            AppEndpoints.apiBaseURL(environment: emptyEnv).absoluteString,
            "https://portal.aurelixes.com"
        )
        XCTAssertEqual(
            AppEndpoints.oauthAuthorizeBaseURL(environment: emptyEnv).absoluteString,
            "https://portal.aurelixes.com/auth/desktop"
        )
        XCTAssertEqual(
            AppEndpoints.portalBaseURL(environment: emptyEnv).absoluteString,
            "https://portal.aurelixes.com"
        )
        XCTAssertEqual(
            AppEndpoints.registerURL(environment: emptyEnv).absoluteString,
            "https://portal.aurelixes.com/register"
        )
        XCTAssertEqual(
            AppEndpoints.pricingURL(environment: emptyEnv).absoluteString,
            "https://portal.aurelixes.com/pricing"
        )
        XCTAssertEqual(
            AppEndpoints.updateFeedURL(environment: emptyEnv).absoluteString,
            "https://releases.aurelixes.com/macos/appcast.xml"
        )
        XCTAssertEqual(
            AurelixContractConstants.resolveAPIBaseURL(environment: emptyEnv),
            AppEndpoints.apiBaseURL(environment: emptyEnv)
        )
    }

    func testEnvironmentOverridesAndTrailingSlashNormalization() {
        let env: [String: String] = [
            AppEndpoints.apiBaseURLKey: "https://api.example.org///",
            AppEndpoints.updateFeedURLKey: "https://cdn.example.org/macos/appcast.xml/",
            AppEndpoints.extraBypassDomainsKey: "legacy.example.org, *.compat.example.org, 127.0.0.1, localhost",
        ]

        XCTAssertEqual(
            AppEndpoints.apiBaseURL(environment: env).absoluteString,
            "https://api.example.org"
        )
        XCTAssertEqual(
            AppEndpoints.oauthAuthorizeBaseURL(environment: env).absoluteString,
            "https://api.example.org/auth/desktop"
        )
        XCTAssertEqual(
            AppEndpoints.portalBaseURL(environment: env).absoluteString,
            "https://api.example.org"
        )
        XCTAssertEqual(
            AppEndpoints.registerURL(environment: env).absoluteString,
            "https://api.example.org/register"
        )
        XCTAssertEqual(
            AppEndpoints.pricingURL(environment: env).absoluteString,
            "https://api.example.org/pricing"
        )
        XCTAssertEqual(
            AppEndpoints.updateFeedURL(environment: env).absoluteString,
            "https://cdn.example.org/macos/appcast.xml"
        )

        XCTAssertEqual(
            AppEndpoints.selfBypassDomains(environment: env),
            [
                "api.example.org",
                "cdn.example.org",
                "legacy.example.org",
                "compat.example.org",
            ]
        )
    }

    func testExplicitPortalRegisterPricingOverrides() {
        let env: [String: String] = [
            AppEndpoints.apiBaseURLKey: "https://api.example.org",
            AppEndpoints.portalBaseURLKey: "https://web.example.org/",
            AppEndpoints.registerURLKey: "https://auth.example.org/signup",
            AppEndpoints.pricingURLKey: "https://shop.example.org/plans",
        ]

        XCTAssertEqual(
            AppEndpoints.portalBaseURL(environment: env).absoluteString,
            "https://web.example.org"
        )
        XCTAssertEqual(
            AppEndpoints.registerURL(environment: env).absoluteString,
            "https://auth.example.org/signup"
        )
        XCTAssertEqual(
            AppEndpoints.pricingURL(environment: env).absoluteString,
            "https://shop.example.org/plans"
        )
        let bypass = AppEndpoints.selfBypassDomains(environment: env)
        XCTAssertTrue(bypass.contains("api.example.org"))
        XCTAssertTrue(bypass.contains("web.example.org"))
    }

    func testInvalidOrUnresolvedBuildSettingValuesFallBackSafely() {
        let env: [String: String] = [
            AppEndpoints.apiBaseURLKey: "$(AURELIX_API_BASE_URL)",
            AppEndpoints.updateFeedURLKey: "ftp://invalid.example.org/feed.xml",
            AppEndpoints.extraBypassDomainsKey: "$(AURELIX_EXTRA_BYPASS_DOMAINS)",
        ]

        XCTAssertEqual(
            AppEndpoints.apiBaseURL(environment: env),
            AppEndpoints.defaultAPIBaseURL
        )
        XCTAssertEqual(
            AppEndpoints.updateFeedURL(environment: env),
            AppEndpoints.defaultUpdateFeedURL
        )
        XCTAssertEqual(
            AppEndpoints.extraBypassDomains(environment: env),
            AppEndpoints.defaultExtraBypassDomains
        )
    }

    func testBypassDomainsAndDNSWildcardDerivations() {
        let emptyEnv: [String: String] = [:]

        let systemBypass = AppDefaults.Network.defaultBypassDomains(environment: emptyEnv)
        XCTAssertTrue(systemBypass.contains("localhost"))
        XCTAssertTrue(systemBypass.contains("127.0.0.1"))
        XCTAssertTrue(systemBypass.contains("192.168.0.0/16"))
        XCTAssertTrue(systemBypass.contains("portal.aurelixes.com"))
        XCTAssertTrue(systemBypass.contains("releases.aurelixes.com"))
        XCTAssertTrue(systemBypass.contains("aurelixes.link"))

        let fakeIPFilters = AppEndpoints.fakeIPFilterDomains(environment: emptyEnv)
        XCTAssertTrue(fakeIPFilters.contains("*.lan"))
        XCTAssertTrue(fakeIPFilters.contains("*.local"))
        XCTAssertTrue(fakeIPFilters.contains("portal.aurelixes.com"))
        XCTAssertTrue(fakeIPFilters.contains("+.portal.aurelixes.com"))
        XCTAssertTrue(fakeIPFilters.contains("releases.aurelixes.com"))
        XCTAssertTrue(fakeIPFilters.contains("+.releases.aurelixes.com"))
        XCTAssertTrue(fakeIPFilters.contains("aurelixes.link"))
        XCTAssertTrue(fakeIPFilters.contains("+.aurelixes.link"))

        let policyDomains = AppEndpoints.directNameserverPolicyDomains(environment: emptyEnv)
        XCTAssertEqual(
            policyDomains,
            [
                "+.portal.aurelixes.com",
                "+.releases.aurelixes.com",
                "+.aurelixes.link",
            ]
        )
    }

    func testMihomoConfigBuilderEmitsDerivedFakeIPFilterAndNameserverPolicy() throws {
        let sourceYAML = """
        proxies: []
        proxy-groups:
          - name: PROXY
            type: select
            proxies:
              - DIRECT
        rules:
          - MATCH,PROXY
        """

        let runtimeYAML = try MihomoConfigBuilder.buildRuntimeConfig(
            from: sourceYAML,
            options: MihomoRuntimeOptions(tunEnabled: true)
        )

        XCTAssertTrue(runtimeYAML.contains("fake-ip-range: \(AppDefaults.Network.fakeIPRange)"))
        XCTAssertTrue(runtimeYAML.contains("fake-ip-filter:"))
        XCTAssertTrue(runtimeYAML.contains("'+.portal.aurelixes.com'"))
        XCTAssertTrue(runtimeYAML.contains("'+.releases.aurelixes.com'"))
        XCTAssertTrue(runtimeYAML.contains("'+.aurelixes.link'"))
        XCTAssertTrue(runtimeYAML.contains("nameserver-policy:"))
        XCTAssertTrue(runtimeYAML.contains("'+.portal.aurelixes.com':"))
    }
}
