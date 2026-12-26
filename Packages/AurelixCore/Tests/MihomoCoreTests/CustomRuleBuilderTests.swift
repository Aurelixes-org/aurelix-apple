import AurelixShared
import Foundation
@testable import MihomoCore
import XCTest

final class CustomRuleBuilderTests: XCTestCase {
    func testInputParserDomainsURLsAndIPs() throws {
        // Auto domain -> DOMAIN-SUFFIX
        let domain = try CustomRuleInputParser.parse(rawInput: "Example.COM").get()
        XCTAssertEqual(domain, ParsedCustomRuleInput(matchType: .domainSuffix, value: "example.com"))

        // URL wrapper & wildcard stripping
        let url = try CustomRuleInputParser.parse(rawInput: "https://api.example.com:8443/v1/test?foo=bar").get()
        XCTAssertEqual(url, ParsedCustomRuleInput(matchType: .domainSuffix, value: "api.example.com"))

        let wildcard = try CustomRuleInputParser.parse(rawInput: "*.corp.internal").get()
        XCTAssertEqual(wildcard, ParsedCustomRuleInput(matchType: .domainSuffix, value: "corp.internal"))

        // Explicit exact domain & keyword
        let exact = try CustomRuleInputParser.parse(rawInput: "docs.apple.com", preferredMatchType: .domain).get()
        XCTAssertEqual(exact, ParsedCustomRuleInput(matchType: .domain, value: "docs.apple.com"))

        let keyword = try CustomRuleInputParser.parse(rawInput: "OpenAI", preferredMatchType: .domainKeyword).get()
        XCTAssertEqual(keyword, ParsedCustomRuleInput(matchType: .domainKeyword, value: "openai"))

        // IPv4 bare & CIDR
        let ipv4 = try CustomRuleInputParser.parse(rawInput: "1.1.1.1").get()
        XCTAssertEqual(ipv4, ParsedCustomRuleInput(matchType: .ipCIDR, value: "1.1.1.1/32"))

        let ipv4CIDR = try CustomRuleInputParser.parse(rawInput: "10.0.0.0/8").get()
        XCTAssertEqual(ipv4CIDR, ParsedCustomRuleInput(matchType: .ipCIDR, value: "10.0.0.0/8"))

        // IPv6 bare, bracketed with port, and CIDR
        let ipv6 = try CustomRuleInputParser.parse(rawInput: "2001:db8::1").get()
        XCTAssertEqual(ipv6, ParsedCustomRuleInput(matchType: .ipCIDR6, value: "2001:db8::1/128"))

        let ipv6Bracketed = try CustomRuleInputParser.parse(rawInput: "[2001:db8::2]:443").get()
        XCTAssertEqual(ipv6Bracketed, ParsedCustomRuleInput(matchType: .ipCIDR6, value: "2001:db8::2/128"))

        let ipv6CIDR = try CustomRuleInputParser.parse(rawInput: "2001:db8::/32").get()
        XCTAssertEqual(ipv6CIDR, ParsedCustomRuleInput(matchType: .ipCIDR6, value: "2001:db8::/32"))

        // Invalid inputs rejected
        XCTAssertThrowsError(try CustomRuleInputParser.parse(rawInput: "").get())
        XCTAssertThrowsError(try CustomRuleInputParser.parse(rawInput: "bad,rule").get())
        XCTAssertThrowsError(try CustomRuleInputParser.parse(rawInput: "notadomain").get())
        XCTAssertThrowsError(try CustomRuleInputParser.parse(rawInput: "999.1.1.1").get())
        XCTAssertThrowsError(try CustomRuleInputParser.parse(rawInput: "10.0.0.0/33").get())
    }

    func testConfigBuilderPrependsEnabledCustomRulesAndResolvesPrimaryGroup() throws {
        let sourceYAML = """
        proxies:
          - name: HK-01
            type: ss
        proxy-groups:
          - name: Aurelix Select
            type: select
            proxies:
              - HK-01
        rules:
          - DOMAIN-SUFFIX,cn,DIRECT
          - MATCH,Aurelix Select
        """

        let customRules = [
            CustomRule(matchType: .domainSuffix, value: "example.com", action: .proxy, isEnabled: true),
            CustomRule(matchType: .ipCIDR, value: "1.2.3.4/32", action: .direct, isEnabled: true),
            CustomRule(matchType: .domain, value: "ads.example.net", action: .reject, isEnabled: true),
            CustomRule(matchType: .domainSuffix, value: "disabled.test", action: .direct, isEnabled: false),
        ]

        let options = MihomoRuntimeOptions(
            socketPath: "/tmp/test-custom-rules.sock",
            customRules: customRules
        )

        let built = try MihomoConfigBuilder.buildRuntimeConfig(from: sourceYAML, options: options)

        let proxyRule = "  - \"DOMAIN-SUFFIX,example.com,Aurelix Select\""
        let directIPRule = "  - IP-CIDR,1.2.3.4/32,DIRECT,no-resolve"
        let rejectRule = "  - DOMAIN,ads.example.net,REJECT"
        let existingRule = "  - DOMAIN-SUFFIX,cn,DIRECT"

        XCTAssertTrue(built.contains(proxyRule))
        XCTAssertTrue(built.contains(directIPRule))
        XCTAssertTrue(built.contains(rejectRule))
        XCTAssertFalse(built.contains("disabled.test"))

        let proxyIdx = try XCTUnwrap(built.range(of: proxyRule)?.lowerBound)
        let ipIdx = try XCTUnwrap(built.range(of: directIPRule)?.lowerBound)
        let rejectIdx = try XCTUnwrap(built.range(of: rejectRule)?.lowerBound)
        let existingIdx = try XCTUnwrap(built.range(of: existingRule)?.lowerBound)

        XCTAssertLessThan(proxyIdx, ipIdx)
        XCTAssertLessThan(ipIdx, rejectIdx)
        XCTAssertLessThan(rejectIdx, existingIdx)
    }

    func testConfigBuilderHandlesMissingOrEmptyRulesSection() throws {
        let sourceWithoutRules = """
        proxies:
          - name: JP-01
            type: ss
        proxy-groups:
          - name: Proxy
            type: select
            proxies:
              - JP-01
        """

        let rule = CustomRule(matchType: .domainSuffix, value: "openai.com", action: .proxy)
        let built = try MihomoConfigBuilder.buildRuntimeConfig(
            from: sourceWithoutRules,
            options: MihomoRuntimeOptions(customRules: [rule])
        )
        XCTAssertTrue(built.contains("rules:\n  - DOMAIN-SUFFIX,openai.com,Proxy"))

        let sourceEmptyRules = """
        proxies: []
        proxy-groups:
          - name: Proxy
            type: select
            proxies: [DIRECT]
        rules: []
        """
        let builtEmpty = try MihomoConfigBuilder.buildRuntimeConfig(
            from: sourceEmptyRules,
            options: MihomoRuntimeOptions(customRules: [rule])
        )
        XCTAssertTrue(builtEmpty.contains("rules:\n  - DOMAIN-SUFFIX,openai.com,Proxy"))
        XCTAssertFalse(builtEmpty.contains("rules: []"))
    }

    func testRuleMatchesActiveConnections() throws {
        let json = """
        {
          "id": "c1",
          "metadata": {
            "network": "tcp",
            "type": "HTTPS",
            "sourceIP": "127.0.0.1",
            "destinationIP": "10.20.30.40",
            "sourcePort": "50000",
            "destinationPort": "443",
            "host": "api.example.com",
            "processPath": "/usr/bin/curl"
          },
          "upload": 0,
          "download": 0,
          "start": "",
          "chains": ["DIRECT"],
          "rule": "MATCH",
          "rulePayload": null
        }
        """
        let conn = try JSONDecoder().decode(MihomoConnection.self, from: Data(json.utf8))

        XCTAssertTrue(CustomRule(matchType: .domainSuffix, value: "example.com", action: .direct).matchesConnection(conn))
        XCTAssertTrue(CustomRule(matchType: .domain, value: "api.example.com", action: .direct).matchesConnection(conn))
        XCTAssertFalse(CustomRule(matchType: .domain, value: "example.com", action: .direct).matchesConnection(conn))
        XCTAssertTrue(CustomRule(matchType: .domainKeyword, value: "example", action: .proxy).matchesConnection(conn))
        XCTAssertTrue(CustomRule(matchType: .ipCIDR, value: "10.20.0.0/16", action: .direct).matchesConnection(conn))
        XCTAssertFalse(CustomRule(matchType: .ipCIDR, value: "10.21.0.0/16", action: .direct).matchesConnection(conn))
    }
}
