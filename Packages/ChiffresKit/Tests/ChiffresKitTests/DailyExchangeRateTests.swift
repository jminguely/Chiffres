import Foundation
import Testing
@testable import ChiffresCore

@Suite("Daily Exchange Rate Service")
struct DailyExchangeRateTests {

    private actor RequestRecorder {
        var urls: [URL] = []

        func record(_ url: URL?) {
            if let url {
                urls.append(url)
            }
        }

        func count() -> Int {
            urls.count
        }
    }

    private func makeHTTPResponse(url: URL, statusCode: Int) -> HTTPURLResponse {
        HTTPURLResponse(
            url: url,
            statusCode: statusCode,
            httpVersion: "HTTP/1.1",
            headerFields: ["Content-Type": "application/json"]
        )!
    }

    @Test("Decodes Frankfurter v2 JSON into exact Decimal, converts, and formats rate & amount")
    func decodesAndConvertsExactDecimal() async throws {
        let recorder = RequestRecorder()
        let service = DailyExchangeRateService(dataLoader: { request in
            await recorder.record(request.url)
            let url = try #require(request.url)
            let body = #"{"date":"2025-05-02","base":"EUR","quote":"CHF","rate":0.93601}"#
            return (Data(body.utf8), self.makeHTTPResponse(url: url, statusCode: 200))
        })

        let txDate = try #require(SwissFormat.parseISODay("2025-05-02"))
        let quote = try await service.fetchDailyRate(from: "eur", to: "chf", on: txDate)

        #expect(quote.baseCurrency == "EUR")
        #expect(quote.targetCurrency == "CHF")
        #expect(quote.rate == Decimal(string: "0.93601"))
        #expect(quote.source == "Frankfurter")
        #expect(quote.convert(Decimal(100)) == Decimal(string: "93.60"))
        #expect(quote.formattedConvertedAmount(Decimal(100)) == "93.60")
        #expect(quote.formattedRate == "0.93601")

        let roundQuote = DailyExchangeRateQuote(
            baseCurrency: "EUR",
            targetCurrency: "CHF",
            rate: Decimal(string: "0.936")!,
            rateDate: txDate,
            requestedDate: txDate,
            source: "Frankfurter"
        )
        #expect(roundQuote.formattedRate == "0.9360")

        let urls = await recorder.urls
        #expect(urls.count == 1)
        #expect(urls.first?.absoluteString == "https://api.frankfurter.dev/v2/rate/EUR/CHF?date=2025-05-02")

        // Verify low-unit currency rate formatting retains up to 6 decimals (e.g. JPY)
        let jpyQuote = DailyExchangeRateQuote(
            baseCurrency: "JPY",
            targetCurrency: "CHF",
            rate: Decimal(string: "0.005612")!,
            rateDate: txDate,
            requestedDate: txDate,
            source: "Frankfurter"
        )
        #expect(jpyQuote.formattedRate == "0.005612")
        #expect(jpyQuote.formattedConvertedAmount(Decimal(1000)) == "5.61")
    }

    @Test("Normalizes currency codes, symbols, whitespace, and rejects invalid codes")
    func normalizesCurrencyCodes() {
        #expect(DailyExchangeRateService.normalizeCurrencyCode("  eur ") == "EUR")
        #expect(DailyExchangeRateService.normalizeCurrencyCode("usd") == "USD")
        #expect(DailyExchangeRateService.normalizeCurrencyCode("€") == "EUR")
        #expect(DailyExchangeRateService.normalizeCurrencyCode("$") == "USD")
        #expect(DailyExchangeRateService.normalizeCurrencyCode("US$") == "USD")
        #expect(DailyExchangeRateService.normalizeCurrencyCode("£") == "GBP")
        #expect(DailyExchangeRateService.normalizeCurrencyCode("¥") == "JPY")
        #expect(DailyExchangeRateService.normalizeCurrencyCode("Fr.") == "CHF")
        #expect(DailyExchangeRateService.normalizeCurrencyCode("SFr.") == "CHF")

        #expect(DailyExchangeRateService.normalizeCurrencyCode("") == nil)
        #expect(DailyExchangeRateService.normalizeCurrencyCode("   ") == nil)
        #expect(DailyExchangeRateService.normalizeCurrencyCode("EU") == nil)
        #expect(DailyExchangeRateService.normalizeCurrencyCode("EURO") == nil)
        #expect(DailyExchangeRateService.normalizeCurrencyCode("1234") == nil)
        #expect(DailyExchangeRateService.normalizeCurrencyCode("E1R") == nil)
    }

    @Test("Same currency short-circuits with zero HTTP calls and rate 1")
    func sameCurrencyShortCircuits() async throws {
        let recorder = RequestRecorder()
        let service = DailyExchangeRateService(dataLoader: { request in
            await recorder.record(request.url)
            throw DailyExchangeRateError.networkFailed("Should not be called")
        })

        let txDate = try #require(SwissFormat.parseISODay("2025-05-02"))
        let quote = try await service.fetchDailyRate(from: "chf", to: "CHF", on: txDate)

        #expect(quote.baseCurrency == "CHF")
        #expect(quote.targetCurrency == "CHF")
        #expect(quote.rate == 1)
        #expect(quote.source == "Same currency")
        #expect(await recorder.count() == 0)
    }

    @Test("In-memory cache deduplicates repeated lookups for same pair and day")
    func cachesRepeatedLookups() async throws {
        let recorder = RequestRecorder()
        let service = DailyExchangeRateService(dataLoader: { request in
            await recorder.record(request.url)
            let url = try #require(request.url)
            let body = #"{"date":"2025-05-02","base":"USD","quote":"CHF","rate":0.82554}"#
            return (Data(body.utf8), self.makeHTTPResponse(url: url, statusCode: 200))
        })

        let txDate = try #require(SwissFormat.parseISODay("2025-05-02"))
        let first = try await service.fetchDailyRate(from: "USD", to: "CHF", on: txDate)
        let second = try await service.fetchDailyRate(from: "usd", to: "chf", on: txDate)

        #expect(first == second)
        #expect(await recorder.count() == 1)
    }

    @Test("404 on today or future date falls back to latest rate, while past date throws rateUnavailable")
    func handles404FallbackAndPastDates() async throws {
        let nowDate = try #require(SwissFormat.parseISODay("2026-12-08"))
        let futureDate = try #require(SwissFormat.parseISODay("2026-12-10"))
        let pastDate = try #require(SwissFormat.parseISODay("2025-01-01"))

        let recorder = RequestRecorder()
        let service = DailyExchangeRateService(
            dataLoader: { request in
                await recorder.record(request.url)
                let url = try #require(request.url)
                if url.query != nil {
                    let body = #"{"status":404,"message":"not found"}"#
                    return (Data(body.utf8), self.makeHTTPResponse(url: url, statusCode: 404))
                } else {
                    let body = #"{"date":"2026-12-07","base":"EUR","quote":"CHF","rate":0.92534}"#
                    return (Data(body.utf8), self.makeHTTPResponse(url: url, statusCode: 200))
                }
            },
            now: { nowDate }
        )

        // Future date falls back to /v2/rate/EUR/CHF (no ?date=)
        let futureQuote = try await service.fetchDailyRate(from: "EUR", to: "CHF", on: futureDate)
        #expect(futureQuote.rate == Decimal(string: "0.92534"))
        let urlsAfterFuture = await recorder.urls
        #expect(urlsAfterFuture.count == 2)
        #expect(urlsAfterFuture[0].absoluteString == "https://api.frankfurter.dev/v2/rate/EUR/CHF?date=2026-12-10")
        #expect(urlsAfterFuture[1].absoluteString == "https://api.frankfurter.dev/v2/rate/EUR/CHF")

        // Today also falls back on 404 and caches under today
        let todayQuote = try await service.fetchDailyRate(from: "EUR", to: "CHF", on: nowDate)
        #expect(todayQuote.rate == Decimal(string: "0.92534"))
        let cachedTodayQuote = try await service.fetchDailyRate(from: "EUR", to: "CHF", on: nowDate)
        #expect(cachedTodayQuote == todayQuote)
        #expect(await recorder.count() == 4)

        // Past date throws .rateUnavailable without falling back to latest
        await #expect(throws: DailyExchangeRateError.rateUnavailable(date: "2025-01-01")) {
            _ = try await service.fetchDailyRate(from: "EUR", to: "CHF", on: pastDate)
        }
        #expect(await recorder.count() == 5)
    }

    @Test("422 throws unsupportedCurrency")
    func handles422UnsupportedCurrency() async throws {
        let service = DailyExchangeRateService(dataLoader: { request in
            let url = try #require(request.url)
            let body = #"{"status":422,"message":"invalid currency: XYZ"}"#
            return (Data(body.utf8), self.makeHTTPResponse(url: url, statusCode: 422))
        })

        let txDate = try #require(SwissFormat.parseISODay("2025-05-02"))
        await #expect(throws: DailyExchangeRateError.unsupportedCurrency("XYZ")) {
            _ = try await service.fetchDailyRate(from: "XYZ", to: "CHF", on: txDate)
        }
    }
}
