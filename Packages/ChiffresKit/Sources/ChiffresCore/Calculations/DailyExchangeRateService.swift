import Foundation

public struct DailyExchangeRateQuote: Sendable, Hashable {
    public let baseCurrency: String
    public let targetCurrency: String
    public let rate: Decimal
    public let rateDate: Date
    public let requestedDate: Date
    public let source: String

    public init(
        baseCurrency: String,
        targetCurrency: String,
        rate: Decimal,
        rateDate: Date,
        requestedDate: Date,
        source: String
    ) {
        self.baseCurrency = baseCurrency
        self.targetCurrency = targetCurrency
        self.rate = rate
        self.rateDate = rateDate
        self.requestedDate = requestedDate
        self.source = source
    }

    public func convert(_ amount: Decimal) -> Decimal {
        (amount * rate).rounded(scale: 2)
    }

    public func formattedConvertedAmount(_ amount: Decimal) -> String {
        let converted = convert(amount)
        let formatter = NumberFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.numberStyle = .decimal
        formatter.decimalSeparator = "."
        formatter.usesGroupingSeparator = false
        formatter.minimumFractionDigits = 2
        formatter.maximumFractionDigits = 2
        return formatter.string(from: NSDecimalNumber(decimal: converted))
            ?? String(format: "%.2f", converted.doubleValue)
    }

    public var formattedRate: String {
        let formatter = NumberFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.numberStyle = .decimal
        formatter.decimalSeparator = "."
        formatter.usesGroupingSeparator = false
        formatter.minimumFractionDigits = 4
        formatter.maximumFractionDigits = 6
        return formatter.string(from: NSDecimalNumber(decimal: rate))
            ?? rate.exactString
    }
}

public enum DailyExchangeRateError: LocalizedError, Sendable, Equatable {
    case invalidAmount
    case missingCurrency
    case unsupportedCurrency(String)
    case rateUnavailable(date: String)
    case networkFailed(String)
    case invalidResponse

    public var errorDescription: String? {
        switch self {
        case .invalidAmount:
            return "Enter an original amount greater than 0."
        case .missingCurrency:
            return "Enter a 3-letter currency code (e.g. EUR, USD)."
        case .unsupportedCurrency(let code):
            return "Unsupported currency code: \(code)."
        case .rateUnavailable(let date):
            return "No exchange rate available for \(date)."
        case .networkFailed(let message):
            return "Could not fetch exchange rate: \(message)"
        case .invalidResponse:
            return "Unexpected response from exchange rate service."
        }
    }
}

public actor DailyExchangeRateService {
    public typealias DataLoader = @Sendable (URLRequest) async throws -> (Data, URLResponse)

    public static let shared = DailyExchangeRateService()

    private struct FrankfurterRateResponse: Decodable {
        let date: String
        let base: String
        let quote: String
        let rate: Decimal
    }

    private struct FrankfurterErrorResponse: Decodable {
        let message: String?
    }

    private let dataLoader: DataLoader
    private let now: @Sendable () -> Date
    private var cache: [String: DailyExchangeRateQuote] = [:]

    public init(
        dataLoader: @escaping DataLoader = { req in try await URLSession.shared.data(for: req) },
        now: @escaping @Sendable () -> Date = { Date() }
    ) {
        self.dataLoader = dataLoader
        self.now = now
    }

    public static func normalizeCurrencyCode(_ raw: String) -> String? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        guard !trimmed.isEmpty else { return nil }

        let mapped: String
        switch trimmed {
        case "€":
            mapped = "EUR"
        case "$", "US$":
            mapped = "USD"
        case "£":
            mapped = "GBP"
        case "¥":
            mapped = "JPY"
        case "FR.", "FR", "SFR", "SFR.":
            mapped = "CHF"
        default:
            mapped = trimmed
        }

        let scalars = mapped.unicodeScalars
        guard scalars.count == 3, scalars.allSatisfy({ $0.value >= 65 && $0.value <= 90 }) else {
            return nil
        }
        return mapped
    }

    public func fetchDailyRate(
        from rawBase: String,
        to rawTarget: String,
        on date: Date
    ) async throws -> DailyExchangeRateQuote {
        let trimmedBase = rawBase.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedBase.isEmpty else {
            throw DailyExchangeRateError.missingCurrency
        }
        guard let base = Self.normalizeCurrencyCode(trimmedBase) else {
            throw DailyExchangeRateError.unsupportedCurrency(trimmedBase.uppercased())
        }

        let trimmedTarget = rawTarget.trimmingCharacters(in: .whitespacesAndNewlines)
        let target: String
        if trimmedTarget.isEmpty {
            target = "CHF"
        } else {
            guard let normalizedTarget = Self.normalizeCurrencyCode(trimmedTarget) else {
                throw DailyExchangeRateError.unsupportedCurrency(trimmedTarget.uppercased())
            }
            target = normalizedTarget
        }

        if base == target {
            return DailyExchangeRateQuote(
                baseCurrency: base,
                targetCurrency: target,
                rate: 1,
                rateDate: date,
                requestedDate: date,
                source: "Same currency"
            )
        }

        let isoDay = SwissFormat.isoDay(date)
        let cacheKey = "\(base)->\(target)@\(isoDay)"
        if let cached = cache[cacheKey] {
            return cached
        }

        guard let datedURL = URL(string: "https://api.frankfurter.dev/v2/rate/\(base)/\(target)?date=\(isoDay)") else {
            throw DailyExchangeRateError.invalidResponse
        }

        let (data, httpResponse) = try await performRequest(url: datedURL)

        switch httpResponse.statusCode {
        case 200:
            let quote = try decodeQuote(data: data, expectedBase: base, expectedTarget: target, requestedDate: date)
            cache[cacheKey] = quote
            return quote

        case 404:
            let calendar = Calendar.current
            let requestedDayStart = calendar.startOfDay(for: date)
            let todayStart = calendar.startOfDay(for: now())
            guard requestedDayStart >= todayStart else {
                throw DailyExchangeRateError.rateUnavailable(date: isoDay)
            }
            guard let latestURL = URL(string: "https://api.frankfurter.dev/v2/rate/\(base)/\(target)") else {
                throw DailyExchangeRateError.invalidResponse
            }
            let (latestData, latestResponse) = try await performRequest(url: latestURL)
            if latestResponse.statusCode == 200 {
                let quote = try decodeQuote(data: latestData, expectedBase: base, expectedTarget: target, requestedDate: date)
                if calendar.isDate(date, inSameDayAs: todayStart) {
                    cache[cacheKey] = quote
                }
                return quote
            } else if latestResponse.statusCode == 404 {
                throw DailyExchangeRateError.rateUnavailable(date: isoDay)
            } else if latestResponse.statusCode == 422 {
                throw parseUnsupportedCurrencyError(data: latestData, base: base, target: target)
            } else {
                throw DailyExchangeRateError.networkFailed("HTTP \(latestResponse.statusCode)")
            }

        case 422:
            throw parseUnsupportedCurrencyError(data: data, base: base, target: target)

        default:
            throw DailyExchangeRateError.networkFailed("HTTP \(httpResponse.statusCode)")
        }
    }

    private func performRequest(url: URL) async throws -> (Data, HTTPURLResponse) {
        var request = URLRequest(url: url)
        request.timeoutInterval = 10
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue("Chiffres", forHTTPHeaderField: "User-Agent")

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await dataLoader(request)
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            throw DailyExchangeRateError.networkFailed(error.localizedDescription)
        }

        guard let httpResponse = response as? HTTPURLResponse else {
            throw DailyExchangeRateError.invalidResponse
        }
        return (data, httpResponse)
    }

    private func decodeQuote(
        data: Data,
        expectedBase: String,
        expectedTarget: String,
        requestedDate: Date
    ) throws -> DailyExchangeRateQuote {
        let decoded: FrankfurterRateResponse
        do {
            decoded = try JSONDecoder().decode(FrankfurterRateResponse.self, from: data)
        } catch {
            throw DailyExchangeRateError.invalidResponse
        }

        guard decoded.rate > 0 else {
            throw DailyExchangeRateError.invalidResponse
        }

        let rateDate = SwissFormat.parseISODay(decoded.date) ?? requestedDate
        let base = Self.normalizeCurrencyCode(decoded.base) ?? expectedBase
        let target = Self.normalizeCurrencyCode(decoded.quote) ?? expectedTarget

        return DailyExchangeRateQuote(
            baseCurrency: base,
            targetCurrency: target,
            rate: decoded.rate,
            rateDate: rateDate,
            requestedDate: requestedDate,
            source: "Frankfurter"
        )
    }

    private func parseUnsupportedCurrencyError(
        data: Data,
        base: String,
        target: String
    ) -> DailyExchangeRateError {
        if let errPayload = try? JSONDecoder().decode(FrankfurterErrorResponse.self, from: data),
           let msg = errPayload.message?.uppercased(),
           msg.contains(target),
           !msg.contains(base) {
            return .unsupportedCurrency(target)
        }
        return .unsupportedCurrency(base)
    }
}
