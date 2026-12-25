import Foundation
import AppKit
import CoreImage

public enum AuthorLinks {
    public static let mynotchSite = URL(string: "https://mynotch.vercel.app")!
    public static let supportPage = URL(string: "https://mynotch.vercel.app/#support")!
    public static let blogSite = URL(string: "https://labsnotes.xyz")!
    public static let workshopSite = URL(string: "https://workshop.labsnotes.xyz")!
    public static let telegramFunnel = URL(string: "https://t.me/aidevsecopsbot")!
    public static let telegramDonate = URL(string: "https://t.me/aidevsecopsbot?start=donate_mynotch")!
    public static let xProfile = URL(string: "https://x.com/ViceBuilder")!
    public static let githubProfile = URL(string: "https://github.com/LookForExcuses")!
    public static let githubRepo = URL(string: "https://github.com/LookForExcuses/mynotch")!
    public static let youtubeChannel = URL(string: "https://www.youtube.com/@SynapseAIBlog")!
    public static let donateConfigEndpoint = URL(string: "https://mynotch.vercel.app/api/donate?project=mynotch")!
}

public struct DonationStarsTier: Codable, Equatable, Identifiable {
    public let stars: Int
    public let label: String

    public var id: Int { stars }

    public init(stars: Int, label: String) {
        self.stars = stars
        self.label = label
    }
}

public struct DonationWalletItem: Codable, Equatable, Identifiable {
    public let network: String
    public let symbol: String
    public let shortTitle: String
    public let label: String
    public let address: String
    public let deepLink: String?
    public let explorerUrl: String?

    public var id: String { network }

    public init(
        network: String,
        symbol: String,
        shortTitle: String,
        label: String,
        address: String,
        deepLink: String? = nil,
        explorerUrl: String? = nil
    ) {
        self.network = network
        self.symbol = symbol
        self.shortTitle = shortTitle
        self.label = label
        self.address = address
        self.deepLink = deepLink
        self.explorerUrl = explorerUrl
    }

    public var qrPayload: String {
        if let dl = deepLink, !dl.isEmpty {
            return dl
        }
        return address
    }
}

public struct DonationLinkItem: Codable, Equatable, Identifiable {
    public let provider: String
    public let title: String
    public let url: String

    public var id: String { provider }

    public init(provider: String, title: String, url: String) {
        self.provider = provider
        self.title = title
        self.url = url
    }
}

public enum DonationLoadState: Equatable {
    case idle
    case loading
    case loaded
    case error(String)
}

private struct DonationAPIResponse: Codable {
    struct StarsBlock: Codable {
        let enabled: Bool?
        let botDeepLink: String?
        let tiers: [DonationStarsTier]?
    }
    struct StatsBlock: Codable {
        let donationsCount: Int?
    }
    let ok: Bool?
    let telegramStars: StarsBlock?
    let wallets: [DonationWalletItem]?
    let links: [DonationLinkItem]?
    let stats: StatsBlock?
}

public final class DonationService: ObservableObject {
    public static let shared = DonationService()

    @Published public var loadState: DonationLoadState = .idle
    @Published public var wallets: [DonationWalletItem] = []
    @Published public var links: [DonationLinkItem] = []
    @Published public var selectedNetwork: String = ""
    @Published public var botDonateURL: URL = AuthorLinks.telegramDonate
    @Published public var copiedFeedbackNetwork: String = ""
    @Published public var donationsCount: Int = 0

    public static let supportedCatalogLabels: [(code: String, title: String)] = [
        ("TON", "TON + USDT"),
        ("TRC20", "USDT TRC-20"),
        ("ERC20", "ETH / ERC-20"),
        ("BASE", "Base L2"),
        ("SOL", "Solana"),
        ("BTC", "Bitcoin"),
    ]

    private let cacheURL: URL
    private var lastFetchDate: Date?

    public init(cacheDirectory: URL? = nil) {
        let baseDir = cacheDirectory ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".mynotch")
        self.cacheURL = baseDir.appendingPathComponent("donate-config.json")
        loadCachedIfPresent()
    }

    public var activeWallet: DonationWalletItem? {
        if let match = wallets.first(where: { $0.network == selectedNetwork }) {
            return match
        }
        return wallets.first
    }

    public func selectNetwork(_ network: String) {
        selectedNetwork = network
    }

    public func copyAddress(_ wallet: DonationWalletItem) {
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setString(wallet.address, forType: .string)
        copiedFeedbackNetwork = wallet.network
        let captured = wallet.network
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.2) { [weak self] in
            if self?.copiedFeedbackNetwork == captured {
                self?.copiedFeedbackNetwork = ""
            }
        }
    }

    public func refreshIfNeeded(force: Bool = false) {
        if !force, let last = lastFetchDate, Date().timeIntervalSince(last) < 60, loadState == .loaded {
            return
        }
        fetchRemoteConfig()
    }

    public func fetchRemoteConfig(endpoint: URL = AuthorLinks.donateConfigEndpoint) {
        loadState = .loading
        var req = URLRequest(url: endpoint)
        req.timeoutInterval = 8
        req.cachePolicy = .reloadIgnoringLocalCacheData
        req.setValue("MyNotch/\(AppVersion.current)", forHTTPHeaderField: "User-Agent")

        URLSession.shared.dataTask(with: req) { [weak self] data, resp, err in
            DispatchQueue.main.async {
                guard let self = self else { return }
                if let err = err {
                    if self.wallets.isEmpty && self.links.isEmpty {
                        self.loadState = .error("Нет связи с сервером реквизитов (\(err.localizedDescription)). Доступна оплата в Telegram-боте.")
                    } else {
                        self.loadState = .loaded
                    }
                    return
                }
                let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
                guard let data = data, (200...299).contains(code) else {
                    if self.wallets.isEmpty && self.links.isEmpty {
                        self.loadState = .error("Сервер реквизитов временно недоступен (HTTP \(code)). Откройте донат-бота в Telegram.")
                    } else {
                        self.loadState = .loaded
                    }
                    return
                }
                guard self.applyJSONData(data) else {
                    if self.wallets.isEmpty && self.links.isEmpty {
                        self.loadState = .error("Не удалось разобрать ответ реквизитов. Используйте кнопку Telegram-бота.")
                    }
                    return
                }
                self.lastFetchDate = Date()
                self.saveCache(data)
                self.loadState = .loaded
            }
        }.resume()
    }

    @discardableResult
    public func applyJSONData(_ data: Data) -> Bool {
        guard let decoded = try? JSONDecoder().decode(DonationAPIResponse.self, from: data),
              decoded.ok != false else {
            return false
        }
        let nextWallets = (decoded.wallets ?? []).filter { !$0.address.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        let nextLinks = (decoded.links ?? []).filter { !$0.url.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        wallets = nextWallets
        links = nextLinks
        donationsCount = max(0, decoded.stats?.donationsCount ?? 0)
        if let deepStr = decoded.telegramStars?.botDeepLink, let u = URL(string: deepStr) {
            botDonateURL = u
        }
        if !nextWallets.contains(where: { $0.network == selectedNetwork }) {
            selectedNetwork = nextWallets.first?.network ?? ""
        }
        return true
    }

    private func loadCachedIfPresent() {
        guard let data = try? Data(contentsOf: cacheURL) else { return }
        if applyJSONData(data) {
            loadState = .loaded
        }
    }

    private func saveCache(_ data: Data) {
        let dir = cacheURL.deletingLastPathComponent()
        let fm = FileManager.default
        try? fm.createDirectory(at: dir, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        try? data.write(to: cacheURL, options: .atomic)
        try? fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: cacheURL.path)
    }

    /// Генерирует чёткий векторно-масштабированный QR-код без размытия пикселей (CoreImage CIQRCodeGenerator).
    public static func generateQRCodeImage(for payload: String, size: CGFloat = 112) -> NSImage? {
        let clean = payload.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty, let data = clean.data(using: .utf8),
              let filter = CIFilter(name: "CIQRCodeGenerator") else {
            return nil
        }
        filter.setValue(data, forKey: "inputMessage")
        filter.setValue("M", forKey: "inputCorrectionLevel")
        guard let ciImg = filter.outputImage else { return nil }

        let extent = ciImg.extent.integral
        guard extent.width > 0, extent.height > 0 else { return nil }
        let scale = max(2.0, floor((size * 2.0) / max(extent.width, extent.height)))
        let scaled = ciImg.transformed(by: CGAffineTransform(scaleX: scale, y: scale))

        let context = CIContext(options: nil)
        guard let cgImg = context.createCGImage(scaled, from: scaled.extent) else { return nil }
        return NSImage(cgImage: cgImg, size: NSSize(width: size, height: size))
    }
}
