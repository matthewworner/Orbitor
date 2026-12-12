import Foundation

// MARK: - TLE Fetcher Errors

enum TLEFetcherError: Error, LocalizedError {
    case networkError(underlying: Error)
    case invalidResponse(statusCode: Int)
    case parsingError(category: String, reason: String)
    case cacheCorrupted
    case noDataAvailable
    
    var errorDescription: String? {
        switch self {
        case .networkError(let error):
            return "Network error: \(error.localizedDescription)"
        case .invalidResponse(let code):
            return "Invalid server response: HTTP \(code)"
        case .parsingError(let category, let reason):
            return "Failed to parse \(category) TLE data: \(reason)"
        case .cacheCorrupted:
            return "TLE cache is corrupted"
        case .noDataAvailable:
            return "No TLE data available"
        }
    }
}

// MARK: - TLE Validation Result

struct TLEValidationResult {
    let isValid: Bool
    let satelliteName: String
    let line1: String
    let line2: String
    let errors: [String]
    
    static func invalid(errors: [String]) -> TLEValidationResult {
        return TLEValidationResult(isValid: false, satelliteName: "", line1: "", line2: "", errors: errors)
    }
}

// MARK: - Fetch Statistics

struct TLEFetchStatistics {
    let category: String
    let totalLines: Int
    let validSatellites: Int
    let invalidEntries: Int
    let fetchDuration: TimeInterval
    let timestamp: Date
}

// MARK: - TLE Fetcher

/// Fetches, validates, and caches TLE (Two-Line Element) data for satellites
/// Implements robust error handling, checksum validation, and statistics tracking
class TLEFetcher {
    
    // MARK: - Properties
    
    private let cacheDirectory: URL
    private let seedFile: URL?
    private let session: URLSession
    private var lastFetchStatistics: [TLEFetchStatistics] = []
    
    /// CelesTrak API endpoints for different satellite categories
    private let tleEndpoints: [(category: String, url: String, priority: Int)] = [
        ("active", "https://celestrak.org/NORAD/elements/gp.php?GROUP=active&FORMAT=tle", 1),
        ("starlink", "https://celestrak.org/NORAD/elements/gp.php?GROUP=starlink&FORMAT=tle", 2),
        ("stations", "https://celestrak.org/NORAD/elements/gp.php?GROUP=stations&FORMAT=tle", 1),
        ("cosmos_debris", "https://celestrak.org/NORAD/elements/gp.php?GROUP=cosmos-2251-debris&FORMAT=tle", 3),
        ("fengyun_debris", "https://celestrak.org/NORAD/elements/gp.php?GROUP=fengyun-1c-debris&FORMAT=tle", 3),
        ("iridium_debris", "https://celestrak.org/NORAD/elements/gp.php?GROUP=iridium-33-debris&FORMAT=tle", 3)
    ]
    
    // MARK: - Initialization
    
    /// `seedFile`: a bundled snapshot in the cache's own format (`8K/tle_snapshot.json`) — the floor
    /// under every group, so a first run, an offline Mac or a refused download still draws the swarm.
    init(cacheDirectory: URL? = nil, seedFile: URL? = nil) {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        self.cacheDirectory = cacheDirectory ?? appSupport.appendingPathComponent("NatureVsNoise/TLECache")
        self.seedFile = seedFile
        try? FileManager.default.createDirectory(at: self.cacheDirectory, withIntermediateDirectories: true)
        
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 30
        config.timeoutIntervalForResource = 120
        config.waitsForConnectivity = true
        session = URLSession(configuration: config)
    }
    
    // MARK: - Cache Management
    
    /// Every group we hold: the cache (any age — days-old TLEs still draw fine) over the bundled
    /// snapshot. A group missing from one is filled from the other, so the swarm never shrinks to
    /// whatever the last download happened to get (it once showed 2,695 of 18,483 for a day).
    func storedGroups() -> [String: String] {
        let seed = seedFile.flatMap(Self.stored(in:))
        let cached = Self.stored(in: cacheDirectory.appendingPathComponent("tle_data.json"))
        isUsingBundledOnly = (cached == nil)
        storedDate = [seed?.date, cached?.date].compactMap { $0 }.max()
        return (seed?.groups ?? [:]).merging(cached?.groups ?? [:]) { _, newer in newer }
    }

    /// When the newest catalogue `storedGroups()` found was downloaded.
    private(set) var storedDate: Date?
    /// True when no live cache exists yet and the saver is running purely off the bundled snapshot.
    private(set) var isUsingBundledOnly: Bool = true

    private static func stored(in file: URL) -> (groups: [String: String], date: Date?)? {
        guard let data = try? Data(contentsOf: file),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let groups = json["data"] as? [String: String] else { return nil }
        return (groups, (json["timestamp"] as? Double).map(Date.init(timeIntervalSince1970:)))
    }

    /// CelesTrak publishes every 2 hours and refuses — then firewalls — clients that re-download
    /// sooner. Several saver processes share this cache (one per display, plus Settings previews).
    static let minimumFetchInterval: TimeInterval = 2 * 3600

    /// Claims the download slot for every process sharing this cache. False if anyone tried, successful
    /// or not, within `minimumFetchInterval`.
    func claimFetchSlot(now: Date = Date()) -> Bool {
        claimSlot("last_fetch_attempt", every: Self.minimumFetchInterval, now: now)
    }

    private func claimSlot(_ name: String, every interval: TimeInterval, now: Date = Date()) -> Bool {
        let stamp = cacheDirectory.appendingPathComponent(name)
        if let last = (try? FileManager.default.attributesOfItem(atPath: stamp.path))?[.modificationDate] as? Date,
           now.timeIntervalSince(last) < interval {
            return false
        }
        try? Data().write(to: stamp)
        try? FileManager.default.setAttributes([.modificationDate: now], ofItemAtPath: stamp.path)
        return true
    }

    /// SATCAT CSV → one line per object still in Earth orbit with known orbit size:
    /// "id,type,ops,inclination,apogee,perigee,name" (name last — it may contain commas). Nil if the
    /// download doesn't look like the catalog (an error page, a truncated file).
    static func compactSatcat(_ csv: String) -> String? {
        var lines = csv.split(whereSeparator: \.isNewline).makeIterator()
        guard let header = lines.next().map(csvFields) else { return nil }
        let col = Dictionary(header.enumerated().map { ($1, $0) }, uniquingKeysWith: { a, _ in a })
        let names = ["NORAD_CAT_ID", "OBJECT_TYPE", "OPS_STATUS_CODE", "INCLINATION", "APOGEE", "PERIGEE",
                     "OBJECT_NAME", "DECAY_DATE", "ORBIT_CENTER", "DATA_STATUS_CODE"]
        guard names.allSatisfy({ col[$0] != nil }) else { return nil }
        var out: [String] = []
        while let line = lines.next() {
            let f = csvFields(line)
            func v(_ name: String) -> String { let i = col[name]!; return i < f.count ? f[i] : "" }
            guard v("DECAY_DATE").isEmpty, v("ORBIT_CENTER") == "EA",
                  !["NCE", "NIE", "NEA"].contains(v("DATA_STATUS_CODE")),
                  Double(v("INCLINATION")) != nil, Double(v("APOGEE")) != nil, Double(v("PERIGEE")) != nil else { continue }
            out.append([v("NORAD_CAT_ID"), v("OBJECT_TYPE"), v("OPS_STATUS_CODE"), v("INCLINATION"),
                        v("APOGEE"), v("PERIGEE"), v("OBJECT_NAME")].joined(separator: ","))
        }
        return out.count > 1000 ? out.joined(separator: "\n") : nil
    }

    /// Splits one CSV line, honouring double-quoted fields (names like "OBJECT A, B").
    private static func csvFields<S: StringProtocol>(_ line: S) -> [String] {
        var fields: [String] = [], field = "", quoted = false
        for ch in line {
            if ch == "\"" { quoted.toggle() }
            else if ch == ",", !quoted { fields.append(field); field = "" }
            else { field.append(ch) }
        }
        fields.append(field)
        return fields
    }

    // MARK: - Data Fetching
    
    /// Fetch fresh TLE data from CelesTrak with validation
    /// - Parameter categories: Optional filter for specific categories (nil = fetch all)
    /// - Returns: Dictionary of category → validated TLE content
    func fetchTLEData(categories: [String]? = nil) async throws -> [String: String] {
        var tleData: [String: String] = [:]
        var fetchErrors: [String] = []
        
        let endpoints = categories != nil
            ? tleEndpoints.filter { categories!.contains($0.category) }
            : tleEndpoints
        
        for endpoint in endpoints {
            let startTime = Date()
            
            do {
                guard let url = URL(string: endpoint.url) else {
                    fetchErrors.append("Invalid URL for \(endpoint.category)")
                    continue
                }
                
                let (data, response) = try await session.data(from: url)
                
                // Validate HTTP response
                if let httpResponse = response as? HTTPURLResponse {
                    guard (200...299).contains(httpResponse.statusCode) else {
                        fetchErrors.append("\(endpoint.category): HTTP \(httpResponse.statusCode)")
                        continue
                    }
                }
                
                guard let content = String(data: data, encoding: .utf8), !content.isEmpty else {
                    fetchErrors.append("\(endpoint.category): Empty response")
                    continue
                }
                
                // Validate TLE content
                let validationResult = validateTLEContent(content, category: endpoint.category)
                
                if validationResult.validCount > 0 {
                    tleData[endpoint.category] = content
                    
                    let duration = Date().timeIntervalSince(startTime)
                    let stats = TLEFetchStatistics(
                        category: endpoint.category,
                        totalLines: content.components(separatedBy: .newlines).count,
                        validSatellites: validationResult.validCount,
                        invalidEntries: validationResult.invalidCount,
                        fetchDuration: duration,
                        timestamp: Date()
                    )
                    lastFetchStatistics.append(stats)
                    // ponytail: cap to last 50 entries (7 endpoints × hourly × multi-hour = unbounded).
                    if lastFetchStatistics.count > 50 {
                        lastFetchStatistics.removeFirst(lastFetchStatistics.count - 50)
                    }
                    
                    #if DEBUG
                    print("✅ TLEFetcher: \(endpoint.category) - \(validationResult.validCount) satellites (\(String(format: "%.2f", duration))s)")
                    #endif
                } else {
                    fetchErrors.append("\(endpoint.category): No valid TLE entries")
                }
                
            } catch {
                fetchErrors.append("\(endpoint.category): \(error.localizedDescription)")
                #if DEBUG
                print("❌ TLEFetcher: \(endpoint.category) failed - \(error.localizedDescription)")
                #endif
            }
        }
        
        // The full catalog (every object ever launched, ~7 MB) changes slowly: once a day is plenty.
        if categories == nil, claimSlot("last_satcat_attempt", every: 86400),
           let url = URL(string: "https://celestrak.org/pub/satcat.csv"),
           let download = try? await session.data(from: url),
           (download.1 as? HTTPURLResponse)?.statusCode == 200,
           let compact = String(data: download.0, encoding: .utf8).flatMap(Self.compactSatcat) {
            tleData["satcat"] = compact
        }

        guard !tleData.isEmpty else { throw TLEFetcherError.noDataAvailable }
        #if DEBUG
        if !fetchErrors.isEmpty { print("⚠️ TLEFetcher: Fetch completed with errors: \(fetchErrors.joined(separator: ", "))") }
        #endif

        // Merge into what's stored *now* (another saver process may have written meanwhile): a group
        // that failed this time keeps its last good copy instead of vanishing from the swarm.
        let merged = storedGroups().merging(tleData) { _, fresh in fresh }
        saveToCache(merged)
        return merged
    }
    
    // MARK: - TLE Validation
    
    /// Validate a single TLE entry (name + line1 + line2)
    func validateTLE(name: String, line1: String, line2: String) -> TLEValidationResult {
        var errors: [String] = []
        
        let trimmedLine1 = line1.trimmingCharacters(in: .whitespaces)
        let trimmedLine2 = line2.trimmingCharacters(in: .whitespaces)
        
        // Length validation
        if trimmedLine1.count < 69 {
            errors.append("Line 1 too short (\(trimmedLine1.count) chars, need 69)")
        }
        if trimmedLine2.count < 69 {
            errors.append("Line 2 too short (\(trimmedLine2.count) chars, need 69)")
        }
        
        // Line number validation
        if !trimmedLine1.hasPrefix("1 ") {
            errors.append("Line 1 doesn't start with '1 '")
        }
        if !trimmedLine2.hasPrefix("2 ") {
            errors.append("Line 2 doesn't start with '2 '")
        }
        
        // Checksum validation
        if trimmedLine1.count >= 69 {
            let expectedChecksum1 = calculateChecksum(String(trimmedLine1.prefix(68)))
            let actualChecksum1 = Int(String(trimmedLine1.last!)) ?? -1
            if expectedChecksum1 != actualChecksum1 {
                errors.append("Line 1 checksum mismatch (expected \(expectedChecksum1), got \(actualChecksum1))")
            }
        }
        
        if trimmedLine2.count >= 69 {
            let expectedChecksum2 = calculateChecksum(String(trimmedLine2.prefix(68)))
            let actualChecksum2 = Int(String(trimmedLine2.last!)) ?? -1
            if expectedChecksum2 != actualChecksum2 {
                errors.append("Line 2 checksum mismatch (expected \(expectedChecksum2), got \(actualChecksum2))")
            }
        }
        
        // Catalog number match validation
        if trimmedLine1.count >= 7 && trimmedLine2.count >= 7 {
            let catNum1 = trimmedLine1.substring(2, 7).trimmingCharacters(in: .whitespaces)
            let catNum2 = trimmedLine2.substring(2, 7).trimmingCharacters(in: .whitespaces)
            if catNum1 != catNum2 {
                errors.append("Catalog number mismatch (\(catNum1) vs \(catNum2))")
            }
        }
        
        return TLEValidationResult(
            isValid: errors.isEmpty,
            satelliteName: name.trimmingCharacters(in: .whitespaces),
            line1: trimmedLine1,
            line2: trimmedLine2,
            errors: errors
        )
    }
    
    /// Calculate TLE line checksum (modulo 10 checksum algorithm)
    private func calculateChecksum(_ line: String) -> Int {
        var checksum = 0
        for char in line {
            if let digit = Int(String(char)) {
                checksum += digit
            } else if char == "-" {
                checksum += 1
            }
            // Letters, spaces, periods, and '+' count as 0
        }
        return checksum % 10
    }
    
    /// Validate all TLE entries in content and return statistics
    private func validateTLEContent(_ content: String, category: String) -> (validCount: Int, invalidCount: Int) {
        let lines = content.components(separatedBy: .newlines).filter { !$0.isEmpty }
        
        var validCount = 0
        var invalidCount = 0
        
        var i = 0
        while i < lines.count - 2 {
            let name = lines[i]
            let line1 = lines[i + 1]
            let line2 = lines[i + 2]
            
            // Quick check: if line1 starts with "1 " and line2 starts with "2 ", it's a TLE triplet
            if line1.hasPrefix("1 ") && line2.hasPrefix("2 ") {
                let result = validateTLE(name: name, line1: line1, line2: line2)
                if result.isValid {
                    validCount += 1
                } else {
                    invalidCount += 1
                    #if DEBUG
                    if invalidCount <= 5 {
                        print("⚠️ Invalid TLE '\(name.prefix(20))': \(result.errors.joined(separator: ", "))")
                    }
                    #endif
                }
                i += 3
            } else {
                // Not a TLE triplet, skip this line
                i += 1
            }
        }
        
        return (validCount, invalidCount)
    }
    
    // MARK: - Cache Storage
    
    private func saveToCache(_ data: [String: String]) {
        let cacheFile = cacheDirectory.appendingPathComponent("tle_data.json")
        
        let cacheData: [String: Any] = [
            "data": data,
            "timestamp": Date().timeIntervalSince1970,
            "version": 2  // Cache format version for future migrations
        ]
        
        do {
            let jsonData = try JSONSerialization.data(withJSONObject: cacheData, options: .prettyPrinted)
            try jsonData.write(to: cacheFile)
            isUsingBundledOnly = false
            #if DEBUG
            print("💾 TLEFetcher: Cache saved (\(jsonData.count / 1024) KB)")
            #endif
        } catch {
            #if DEBUG
            print("❌ TLEFetcher: Failed to save cache - \(error.localizedDescription)")
            #endif
        }
    }
    
    /// Clear the TLE cache
    func clearCache() {
        let cacheFile = cacheDirectory.appendingPathComponent("tle_data.json")
        try? FileManager.default.removeItem(at: cacheFile)
        #if DEBUG
        print("🗑️ TLEFetcher: Cache cleared")
        #endif
    }
    
    // MARK: - Statistics
    
    /// Get statistics from the last fetch operation
    var fetchStatistics: [TLEFetchStatistics] {
        return lastFetchStatistics
    }
    
    /// Get total satellite count from last fetch
    var totalSatelliteCount: Int {
        return lastFetchStatistics.reduce(0) { $0 + $1.validSatellites }
    }
}

// MARK: - String Extension for TLE Parsing

private extension String {
    /// Safe substring extraction for TLE parsing
    func substring(_ start: Int, _ end: Int) -> String {
        let startIdx = index(startIndex, offsetBy: min(start, count), limitedBy: endIndex) ?? endIndex
        let endIdx = index(startIndex, offsetBy: min(end, count), limitedBy: endIndex) ?? endIndex
        return String(self[startIdx..<endIdx])
    }
}