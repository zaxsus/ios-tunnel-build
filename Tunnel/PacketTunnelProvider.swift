import NetworkExtension

final class PacketTunnelProvider: NEPacketTunnelProvider {
    private let queue = DispatchQueue(label: "hellobpn.tunnel")
    private var generation = 0

    override func startTunnel(options: [String: NSObject]?, completionHandler: @escaping (Error?) -> Void) {
        let provided = options?["config"] as? String
        queue.async { [self] in
            generation += 1
            let attempt = generation
            do {
                guard let proto = protocolConfiguration as? NETunnelProviderProtocol,
                      let options = proto.providerConfiguration,
                      let id = options["id"] as? String else {
                    throw Issue.missing
                }
                let profile: String
                if let provided { profile = provided }
                else {
                    guard let shared = Vault.shared else { throw Issue.missing }
                    let saved = try JSONDecoder().decode(Server.self, from: Data(contentsOf: shared))
                    guard saved.id.uuidString == id else { throw Issue.missing }
                    profile = saved.config
                }
                let data = options["options"] as? Data ?? Data("{}".utf8)
                let config = String(decoding: data, as: UTF8.self)
                let settings = NEPacketTunnelNetworkSettings(tunnelRemoteAddress: "127.0.0.1")
                let v4 = NEIPv4Settings(addresses: ["198.18.0.1"], subnetMasks: ["255.255.255.252"])
                v4.includedRoutes = [.default()]
                settings.ipv4Settings = v4
                let v6 = NEIPv6Settings(addresses: ["fd42:4c55:4d41::1"], networkPrefixLengths: [126])
                v6.includedRoutes = [.default()]
                if options["lan"] as? Bool == true {
                    v4.excludedRoutes = [
                        NEIPv4Route(destinationAddress: "10.0.0.0", subnetMask: "255.0.0.0"),
                        NEIPv4Route(destinationAddress: "172.16.0.0", subnetMask: "255.240.0.0"),
                        NEIPv4Route(destinationAddress: "192.168.0.0", subnetMask: "255.255.0.0")
                    ]
                    v6.excludedRoutes = [NEIPv6Route(destinationAddress: "fc00::", networkPrefixLength: 7)]
                }
                settings.ipv4Settings = v4
                settings.ipv6Settings = v6
                settings.mtu = 1400
                let dns = NEDNSSettings(servers: [options["dns"] as? String ?? "1.1.1.1"])
                dns.matchDomains = [""]
                settings.dnsSettings = dns
                setTunnelNetworkSettings(settings) { [self] error in
                    queue.async { [self] in
                        guard generation == attempt, error == nil else {
                            completionHandler(Issue.tunnel)
                            return
                        }
                        let fd = HelloBPNDescriptor()
                        guard fd >= 3 else { completionHandler(Issue.tunnel); return }
                        let result = profile.withCString { value in config.withCString { HelloBPNStart(fd, value, $0) } }
                        completionHandler(result == 0 ? nil : Issue.core)
                    }
                }
            } catch { completionHandler(error) }
        }
    }

    override func handleAppMessage(_ messageData: Data, completionHandler: ((Data?) -> Void)?) {
        guard let value = (messageData == Data([2]) ? HelloBPNLogs() : HelloBPNStats()) else { completionHandler?(nil); return }
        defer { free(value) }
        completionHandler?(Data(String(cString: value).utf8))
    }

    override func stopTunnel(with reason: NEProviderStopReason, completionHandler: @escaping () -> Void) {
        queue.async { [self] in
            generation += 1
            HelloBPNStop()
            completionHandler()
        }
    }
}
