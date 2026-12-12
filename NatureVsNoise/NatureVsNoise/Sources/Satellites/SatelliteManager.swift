import Foundation

/// Enhanced satellite manager with SGP4 propagation and metadata
class SatelliteManager {

    // MARK: - Satellite Data Structures

    struct Satellite {
        let name: String
        let catalogNumber: Int
        let classification: String
        let internationalDesignator: String
        let epoch: Double
        let meanMotionFirstDerivative: Double
        let meanMotionSecondDerivative: Double
        let bStar: Double
        let ephemerisType: Int
        let elementSetNumber: Int
        let inclination: Double
        let raan: Double
        let eccentricity: Double
        let argumentOfPerigee: Double
        let meanAnomaly: Double
        let meanMotion: Double
        let revolutionNumber: Int
        /// From the catalog, not a published orbit: real size/shape/tilt, estimated orientation and phase.
        var isApproximate = false
        /// Dead satellite, rocket body or fragment (counted as debris whatever its name says).
        var isDefunct = false

        // Derived properties
        var country: String {
            // Extract country code from international designator
            let designator = internationalDesignator
            if designator.count >= 2 {
                let countryCode = String(designator.prefix(2))
                return countryCode
            }
            return "UNK"
        }

        /// CelesTrak names fragments "<PARENT> DEB" and spent stages "<VEHICLE> R/B". The old
        /// substring list ("debris", "cap", "lens"…) matched none of the 2,684 real fragments and
        /// did match CAPELLA radar satellites.
        var isDebris: Bool {
            let upper = name.uppercased()
            return upper.hasSuffix(" DEB") || upper.contains(" DEB ") || upper.contains("R/B") || upper.contains("DEBRIS")
        }

        var organization: String {
            // Map country codes to organizations
            switch country {
            case "US": return "NASA/DoD"
            case "RU", "SU": return "Roscosmos"
            case "CN": return "CNSA"
            case "EU": return "ESA"
            case "JP": return "JAXA"
            case "IN": return "ISRO"
            case "KR": return "KARI"
            case "CA": return "CSA"
            case "AU": return "CSIRO"
            case "BR": return "INPE"
            case "AR": return "CONAE"
            case "IL": return "ISA"
            case "TH": return "GISTDA"
            case "TR": return "TUBITAK"
            case "ZA": return "SANSA"
            case "NG": return "NASRDA"
            case "KE": return "KARI"
            default: return "Private/Other"
            }
        }
    }

    // MARK: - Properties

    var satellites: [Satellite] = [] {
        didSet {
            cachedCensus = nil  // invalidate census when the catalog changes
            catalogGeneration &+= 1  // monotonic; the Metal renderer re-uploads when this changes
        }
    }
    /// Monotonically increasing on every `satellites` assignment. Read by `NatureVsNoiseView`
    /// to know when the GPU upload is stale (the original code only uploaded on the first tick,
    /// so the swarm showed launch-time data forever even after the async fetch refreshed it).
    private(set) var catalogGeneration: UInt64 = 0
    /// When the catalogue being drawn was downloaded from CelesTrak (nil: only the old bundled TLE files).
    private(set) var catalogDate: Date?
    /// True while running purely on the bundled snapshot (no live CelesTrak cache written yet).
    private(set) var isUsingBundledCatalog: Bool = true

    private weak var bundle: Bundle?
    private let tleFetcher: TLEFetcher
    private var updateTimer: Timer?

    // MARK: - Orbital Census

    /// Aggregate counts by classification, for the HUD telemetry dashboard + census panel.
    struct OrbitalCensus {
        var total = 0
        var iss = 0
        var starlink = 0
        var notable = 0
        var active = 0
        var debris = 0
        /// Objects placed from the catalog (`Satellite.isApproximate`) rather than a published orbit.
        var approximate = 0
        /// Everything human-made and still functioning (non-debris).
        var activeTotal: Int { iss + starlink + notable + active }
    }

    private var cachedCensus: OrbitalCensus?

    /// Cached census; computed lazily and invalidated whenever `satellites` changes.
    var census: OrbitalCensus {
        if let c = cachedCensus { return c }
        let c = computeCensus()
        cachedCensus = c
        return c
    }

    private func computeCensus() -> OrbitalCensus {
        var c = OrbitalCensus()
        c.total = satellites.count
        for s in satellites {
            if s.isApproximate { c.approximate += 1 }
            switch classifySatellite(s) {
            case .iss:             c.iss += 1
            case .starlink:        c.starlink += 1
            case .notable:         c.notable += 1
            case .activeSatellite: c.active += 1
            case .debris:          c.debris += 1
            }
        }
        return c
    }

    // MARK: - Initialization

    init(bundle: Bundle? = nil) {
        self.bundle = bundle
        tleFetcher = TLEFetcher(seedFile: (bundle ?? Bundle(for: SatelliteManager.self))
            .url(forResource: "tle_snapshot", withExtension: "json"))
        loadTLEData()
        startUpdateScheduler()
    }

    deinit {
        updateTimer?.invalidate()
    }

    // MARK: - TLE Loading and Parsing

    /// Draw the best catalog we hold right away (cache over bundled snapshot), then refresh if the
    /// shared 2-hour download slot is free.
    private func loadTLEData() {
        let stored = tleFetcher.storedGroups()
        if stored.isEmpty { loadBundledTLEData() } else {
            parseTLEData(stored, downloaded: tleFetcher.storedDate, bundledOnly: tleFetcher.isUsingBundledOnly)
        }
        fetchFreshTLEData()
    }

    private func loadBundledTLEData() {
        // Load multiple TLE files for comprehensive coverage
        let tleFiles = [
            "active_satellites",
            "starlink",
            "iss",
            "debris"
        ]

        var loaded: [Satellite] = []
        for fileName in tleFiles {
            if let content = loadTLEContent(named: fileName) {
                parseTLEContent(content, into: &loaded)
            }
        }
        satellites = Self.uniqued(loaded)

        #if DEBUG
        print("✅ SatelliteManager: Loaded \(satellites.count) satellites from bundle")
        #endif
    }

    private func fetchFreshTLEData() {
        guard tleFetcher.claimFetchSlot() else { return }   // the hourly timer lands here too
        Task {
            do {
                let freshData = try await tleFetcher.fetchTLEData()
                parseTLEData(freshData, downloaded: Date(), bundledOnly: false)
                #if DEBUG
                print("✅ SatelliteManager: Updated with \(satellites.count) fresh satellites")
                #endif
            } catch {
                #if DEBUG
                print("❌ SatelliteManager: Failed to fetch fresh TLE data: \(error)")
                #endif
            }
        }
    }

    private func parseTLEData(_ data: [String: String], downloaded: Date?, bundledOnly: Bool) {
        // ponytail: original called satellites.removeAll() + parseTLEContent (which appends)
        // from a detached Task. Both wrote to `satellites` while the render thread was reading
        // it on every frame — undefined behaviour for a CoW array, with hundreds of chances per
        // multi-hour run (the fetch re-fires hourly). Parse into a local first, publish on
        // main so the only thread that ever touches the stored property is main.
        var parsed: [Satellite] = []
        for (group, content) in data where group != "satcat" {
            parseTLEContent(content, into: &parsed)
        }
        if let satcat = data["satcat"] {
            parsed += Self.approximateSatellites(satcat: satcat, excluding: Set(parsed.map(\.catalogNumber)))
        }
        let unique = Self.uniqued(parsed)
        DispatchQueue.main.async { [weak self] in
            self?.satellites = unique
            self?.catalogDate = downloaded
            self?.isUsingBundledCatalog = bundledOnly
        }
    }

    private func loadTLEContent(named name: String) -> String? {
        let bundle = self.bundle ?? Bundle(for: type(of: self))

        // Priority 1: Bundle resources (root)
        if let bundlePath = bundle.path(forResource: name, ofType: "tle") {
            return try? String(contentsOfFile: bundlePath)
        }

        // Priority 2: Bundle Resources/Data subdirectory
        if let resourcePath = bundle.resourcePath {
            let dataPath = "\(resourcePath)/Data/\(name).tle"
            if FileManager.default.fileExists(atPath: dataPath) {
                return try? String(contentsOfFile: dataPath)
            }
            // Priority 3: Bundle Resources subdirectory (flat structure)
            let resourcesPath = "\(resourcePath)/\(name).tle"
            if FileManager.default.fileExists(atPath: resourcesPath) {
                return try? String(contentsOfFile: resourcesPath)
            }
        }

        #if DEBUG
        // Development fallback - only in debug builds
        let devPaths = [
            "/Users/pro/Projects/Side Projects/Screensaver/Assets/Raw/Data/\(name).tle",
            "/Users/pro/Projects/Secondary/Screensaver/NatureVsNoise/NatureVsNoise/Resources/Data/\(name).tle",
            "/Users/pro/Projects/Secondary/Screensaver/NatureVsNoise/NatureVsNoise/Resources/\(name).tle"
        ]
        for devPath in devPaths {
            if FileManager.default.fileExists(atPath: devPath) {
                return try? String(contentsOfFile: devPath)
            }
        }
        #endif

        return nil
    }

    private func parseTLEContent(_ content: String, into target: inout [Satellite]) {
        let lines = content.components(separatedBy: .newlines).filter { !$0.isEmpty }

        var i = 0
        while i < lines.count - 2 {
            let name = lines[i]
            let line1 = lines[i+1]
            let line2 = lines[i+2]

            if let satellite = parseTLE(name: name, line1: line1, line2: line2) {
                target.append(satellite)
            }

            i += 3
        }
    }

    private func parseTLE(name: String, line1: String, line2: String) -> Satellite? {
        // Parse line 1
        guard line1.count >= 69 else { return nil }
        let line1Chars = Array(line1)

        let classification = String(line1Chars[7])
        let internationalDesignator = String(line1Chars[9..<17]).trimmingCharacters(in: .whitespaces)
        let epochYearStr = String(line1Chars[18..<20])
        let epochDayStr = String(line1Chars[20..<32]).trimmingCharacters(in: .whitespaces)
        let meanMotionFirstDerivativeStr = String(line1Chars[33..<43]).trimmingCharacters(in: .whitespaces)
        let meanMotionSecondDerivativeStr = String(line1Chars[44..<52]).trimmingCharacters(in: .whitespaces)
        let bStarStr = String(line1Chars[53..<61]).trimmingCharacters(in: .whitespaces)
        let ephemerisType = Int(String(line1Chars[62]).trimmingCharacters(in: .whitespaces)) ?? 0
        let elementSetNumberStr = String(line1Chars[64..<68]).trimmingCharacters(in: .whitespaces)

        guard let catalogNumber = Int(String(line1Chars[2..<7]).trimmingCharacters(in: .whitespaces)),
              let epochYear = Int(epochYearStr),
              let epochDay = Double(epochDayStr),
              let meanMotionFirstDerivative = Double(meanMotionFirstDerivativeStr),
              let elementSetNumber = Int(elementSetNumberStr)
        else { return nil }

        // Parse line 2
        guard line2.count >= 69 else { return nil }
        let line2Chars = Array(line2)

        let eccentricityStr = String(line2Chars[26..<33]).trimmingCharacters(in: .whitespaces)

        guard let inclination = Double(String(line2Chars[8..<16]).trimmingCharacters(in: .whitespaces)),
              let raan = Double(String(line2Chars[17..<25]).trimmingCharacters(in: .whitespaces)),
              let argumentOfPerigee = Double(String(line2Chars[34..<42]).trimmingCharacters(in: .whitespaces)),
              let meanAnomaly = Double(String(line2Chars[43..<51]).trimmingCharacters(in: .whitespaces)),
              let meanMotion = Double(String(line2Chars[52..<63]).trimmingCharacters(in: .whitespaces)),
              let revolutionNumber = Int(String(line2Chars[63..<68]).trimmingCharacters(in: .whitespaces))
        else { return nil }

        // Convert epoch to Julian date
        let epoch = calculateEpoch(epochYear: epochYear, epochDay: epochDay)

        // Parse derivatives and B*
        let meanMotionSecondDerivative = parseDerivative(meanMotionSecondDerivativeStr)
        let bStar = parseBStar(bStarStr)

        // Parse eccentricity (remove leading decimal)
        let eccentricity = Double("0." + eccentricityStr) ?? 0.0

        return Satellite(
            name: name.trimmingCharacters(in: .whitespaces),
            catalogNumber: catalogNumber,
            classification: classification,
            internationalDesignator: internationalDesignator,
            epoch: epoch,
            meanMotionFirstDerivative: meanMotionFirstDerivative,
            meanMotionSecondDerivative: meanMotionSecondDerivative,
            bStar: bStar,
            ephemerisType: ephemerisType,
            elementSetNumber: elementSetNumber,
            inclination: inclination * .pi / 180.0, // Convert to radians
            raan: raan * .pi / 180.0,
            eccentricity: eccentricity,
            argumentOfPerigee: argumentOfPerigee * .pi / 180.0,
            meanAnomaly: meanAnomaly * .pi / 180.0,
            meanMotion: meanMotion,
            revolutionNumber: revolutionNumber
        )
    }

    /// TLE epoch → Julian date. Two-digit year (57–99 → 19xx), fractional day-of-year where day 1.0 is
    /// Jan 1 00:00 UTC. (The previous version divided the leap-year terms as Doubles, which left every
    /// epoch ~1.5 h off.)
    static func julianDate(epochYear: Int, epochDay: Double) -> Double {
        let y = (epochYear < 57 ? 2000 : 1900) + epochYear - 1
        let jan0 = 1721424.5 + Double(365 * y + y / 4 - y / 100 + y / 400)
        return jan0 + epochDay
    }

    private func calculateEpoch(epochYear: Int, epochDay: Double) -> Double {
        Self.julianDate(epochYear: epochYear, epochDay: epochDay)
    }

    private func parseDerivative(_ str: String) -> Double {
        guard !str.isEmpty else { return 0.0 }
        let sign = str.hasPrefix("-") ? -1.0 : 1.0
        let magnitude = Double(str.trimmingCharacters(in: CharacterSet(charactersIn: "-+ "))) ?? 0.0
        let exponent = str.contains("e") ? 0.0 : -5.0 // TLE format implies ×10^-5
        return sign * magnitude * pow(10.0, exponent)
    }

    private func parseBStar(_ str: String) -> Double {
        guard !str.isEmpty else { return 0.0 }
        let sign = str.hasPrefix("-") ? -1.0 : 1.0
        let magnitude = Double(str.trimmingCharacters(in: CharacterSet(charactersIn: "-+ "))) ?? 0.0
        let exponent = str.contains("e") ? 0.0 : -5.0 // TLE format implies ×10^-5
        return sign * magnitude * pow(10.0, exponent)
    }

    // MARK: - Update Scheduler

    private func startUpdateScheduler() {
        // Schedule hourly TLE data updates
        updateTimer = Timer.scheduledTimer(withTimeInterval: 3600, repeats: true) { [weak self] _ in
            self?.fetchFreshTLEData()
        }
    }

    /// Pause the hourly refresh timer. Called from `ScreenSaverView.stopAnimation()` so the
    /// saver doesn't keep doing background network + parse work while the user thinks it's off.
    func pauseUpdates() {
        updateTimer?.invalidate()
        updateTimer = nil
    }

    /// Resume (or start) the hourly refresh timer. Idempotent.
    func resumeUpdates() {
        guard updateTimer == nil else { return }
        updateTimer = Timer.scheduledTimer(withTimeInterval: 3600, repeats: true) { [weak self] _ in
            self?.fetchFreshTLEData()
        }
    }
    
    // MARK: - Classification

    /// Classify a satellite for visual rendering
    func classifySatellite(_ satellite: Satellite) -> SatelliteClass {
        satellite.isDefunct ? .debris
            : SatelliteClassifier.classify(name: satellite.name, isDebris: satellite.isDebris, country: satellite.country)
    }

    /// Fixed epoch for catalog-placed objects, so their motion is continuous across swarm rebuilds.
    static let approximateEpoch = 2461000.5

    /// Every catalogued object CelesTrak publishes no orbit group for — dead satellites, rocket bodies,
    /// most debris. SATCAT gives each one's real apogee, perigee and inclination (so it sits in the
    /// right shell, on the right tilt, at the right speed); it doesn't give the orbit's orientation or
    /// where along it the object is, so those are drawn from the catalog number — the same every run.
    /// `satcat` is `TLEFetcher.compactSatcat` output: "id,type,ops,inc,apogee,perigee,name" per line.
    static func approximateSatellites(satcat: String, excluding known: Set<Int>) -> [Satellite] {
        // JSON hands back a bridged NSString; every Substring parse of it re-copied the whole 1.5 MB
        // (quadratic: minutes at launch). One native UTF-8 copy up front.
        var satcat = satcat
        satcat.makeContiguousUTF8()
        var out: [Satellite] = []
        for row in satcat.split(whereSeparator: \.isNewline) {
            let f = row.split(separator: ",", maxSplits: 6, omittingEmptySubsequences: false)
            guard f.count == 7, let id = Int(f[0]), !known.contains(id),
                  let inc = Double(f[3]), let apogee = Double(f[4]), let perigee = Double(f[5]),
                  apogee >= perigee else { continue }
            let a = (apogee + perigee) / 2 + Astro.earthRadiusKm
            var seed = UInt64(id)
            let operational = f[1] == "PAY" && !f[2].isEmpty && "+PBSX".contains(f[2])
            out.append(Satellite(
                name: String(f[6]), catalogNumber: id, classification: "U", internationalDesignator: "",
                epoch: approximateEpoch, meanMotionFirstDerivative: 0, meanMotionSecondDerivative: 0, bStar: 0,
                ephemerisType: 0, elementSetNumber: 0, inclination: inc * .pi / 180,
                raan: splitMix(&seed) * 2 * .pi, eccentricity: (apogee - perigee) / (2 * a),
                argumentOfPerigee: splitMix(&seed) * 2 * .pi, meanAnomaly: splitMix(&seed) * 2 * .pi,
                meanMotion: (Astro.mu / (a * a * a)).squareRoot() * 86400 / (2 * .pi), revolutionNumber: 0,
                isApproximate: true, isDefunct: !operational))
        }
        return out
    }

    /// SplitMix64 → uniform [0, 1): a stable, well-mixed pseudo-random stream per catalog number.
    private static func splitMix(_ state: inout UInt64) -> Double {
        state &+= 0x9E3779B97F4A7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
        z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
        return Double((z ^ (z >> 31)) >> 11) / Double(1 << 53)
    }

    /// CelesTrak groups overlap (every Starlink is also in "active"), so merge by NORAD number —
    /// otherwise the census double-counts ~10k objects.
    static func uniqued(_ satellites: [Satellite]) -> [Satellite] {
        var seen = Set<Int>()
        return satellites.filter { seen.insert($0.catalogNumber).inserted }
    }
}

// MARK: - Astro

/// The little astronomy the scene needs: time, Earth's rotation, the Sun's direction.
/// Frames: ECI/TEME (x = vernal equinox, z = north pole) maps to SceneKit as (x, z, -y), so +Y is
/// north. Earth is 2 scene units in radius.
enum Astro {
    static let earthRadiusKm = 6378.137
    static let sceneUnitsPerKm = 2.0 / earthRadiusKm
    static let mu = 398600.4418          // km³/s²
    static let j2 = 1.08262668e-3

    static func julianDate(_ date: Date) -> Double { date.timeIntervalSince1970 / 86400 + 2440587.5 }

    /// Greenwich mean sidereal time in radians (IAU 1982 linear term — plenty for visuals).
    static func gmst(jd: Double) -> Double {
        let deg = (280.46061837 + 360.98564736629 * (jd - 2451545.0)).truncatingRemainder(dividingBy: 360)
        return deg * .pi / 180
    }

    /// Unit vector to the Sun in ECI (Astronomical Almanac low-precision formula, ~0.01°).
    static func sunDirectionECI(jd: Double) -> SIMD3<Double> {
        let n = jd - 2451545.0
        let rad = Double.pi / 180
        let g = (357.528 + 0.9856003 * n) * rad
        let lambda = (280.460 + 0.9856474 * n + 1.915 * sin(g) + 0.020 * sin(2 * g)) * rad
        let eps = (23.439 - 0.0000004 * n) * rad
        return SIMD3(cos(lambda), cos(eps) * sin(lambda), sin(eps) * sin(lambda))
    }

    /// ECI → SceneKit axes.
    static func scene(_ v: SIMD3<Double>) -> SIMD3<Double> { SIMD3(v.x, v.z, -v.y) }

    static let kmPerAU = 149_597_870.7
    static let geostationaryRadiusKm = 42_164.0

    /// True when Earth (radius 2 scene units, at the origin) blocks the line of sight from `eye` to `p`.
    static func hiddenByEarth(_ p: SIMD3<Double>, from eye: SIMD3<Double>) -> Bool {
        let d = p - eye
        let length = (d * d).sum().squareRoot()
        let u = d / length
        let along = -(eye * u).sum()              // how far along the sight line it passes closest to Earth's centre
        let closest = eye + u * along
        return along > 0 && along < length && (closest * closest).sum() < 4
    }

    // MARK: Planets

    enum Planet: Int, CaseIterable { case mercury, venus, mars, jupiter, saturn, uranus, neptune }

    /// JPL "Approximate Positions of the Planets", Table 1 (1800–2050, ~1′): a (AU), e, I, L,
    /// longitude of perihelion, longitude of node (°) at J2000, then each one's rate per century.
    private static let elements: [[Double]] = [
        [0.38709927, 0.20563593, 7.00497902, 252.25032350, 77.45779628, 48.33076593,
         0.00000037, 0.00001906, -0.00594749, 149472.67411175, 0.16047689, -0.12534081],
        [0.72333566, 0.00677672, 3.39467605, 181.97909950, 131.60246718, 76.67984255,
         0.00000390, -0.00004107, -0.00078890, 58517.81538729, 0.00268329, -0.27769418],
        [1.52371034, 0.09339410, 1.84969142, -4.55343205, -23.94362959, 49.55953891,
         0.00001847, 0.00007882, -0.00813131, 19140.30268499, 0.44441088, -0.29257343],
        [5.20288700, 0.04838624, 1.30439695, 34.39644051, 14.72847983, 100.47390909,
         -0.00011607, -0.00013253, -0.00183714, 3034.74612775, 0.21252668, 0.20469106],
        [9.53667594, 0.05386179, 2.48599187, 49.95424423, 92.59887831, 113.66242448,
         -0.00125060, -0.00050991, 0.00193609, 1222.49362201, -0.41897216, -0.28867794],
        [19.18916464, 0.04725744, 0.77263783, 313.23810451, 170.95427630, 74.01692503,
         -0.00196176, -0.00004397, -0.00242939, 428.48202785, 0.40805281, 0.04240589],
        [30.06992276, 0.00859048, 1.77004347, -55.12002969, 44.96476227, 131.78422574,
         0.00026291, 0.00005105, 0.00035372, 218.45945325, -0.32241464, -0.00508664],
    ]
    private static let earthMoonBarycenter: [Double] = [
        1.00000261, 0.01671123, -0.00001531, 100.46457166, 102.93768193, 0.0,
        0.00000562, -0.00004392, -0.01294668, 35999.37244981, 0.32327364, 0.0]

    /// Heliocentric position in AU, equator and equinox of date (the same axes as ECI/TEME).
    static func heliocentric(_ planet: Planet?, jd: Double) -> SIMD3<Double> {
        let el = planet.map { elements[$0.rawValue] } ?? earthMoonBarycenter
        let T = (jd - 2451545.0) / 36525
        let rad = Double.pi / 180
        let a = el[0] + el[6] * T, e = el[1] + el[7] * T
        let I = (el[2] + el[8] * T) * rad, L = el[3] + el[9] * T
        let peri = el[4] + el[10] * T, node = (el[5] + el[11] * T) * rad
        let w = peri * rad - node
        let M = (L - peri).truncatingRemainder(dividingBy: 360) * rad
        var E = M + e * sin(M)
        for _ in 0..<6 { E -= (E - e * sin(E) - M) / (1 - e * cos(E)) }
        let xp = a * (cos(E) - e), yp = a * (1 - e * e).squareRoot() * sin(E)
        let x = (cos(w) * cos(node) - sin(w) * sin(node) * cos(I)) * xp + (-sin(w) * cos(node) - cos(w) * sin(node) * cos(I)) * yp
        let y = (cos(w) * sin(node) + sin(w) * cos(node) * cos(I)) * xp + (-sin(w) * sin(node) + cos(w) * cos(node) * cos(I)) * yp
        let z = sin(w) * sin(I) * xp + cos(w) * sin(I) * yp
        // J2000 ecliptic → ecliptic and equator of date (general precession, 50″/yr), so planets share
        // the frame of the TEME satellites, GMST and the almanac Sun. Without it they sit 0.36° off.
        let p = 1.396971 * T * rad
        let xd = x * cos(p) - y * sin(p), yd = x * sin(p) + y * cos(p)
        let eps = (23.43928 - 0.0130042 * T) * rad
        return SIMD3(xd, cos(eps) * yd - sin(eps) * z, sin(eps) * yd + cos(eps) * z)
    }

    /// Earth → planet in AU, ECI axes.
    static func geocentric(_ planet: Planet, jd: Double) -> SIMD3<Double> {
        heliocentric(planet, jd: jd) - heliocentric(nil, jd: jd)
    }

    /// Earth → Moon in km, ECI axes (Astronomical Almanac low-precision lunar formula + main
    /// evection/variation terms; ~0.1–0.3° in longitude/latitude, accurate phases and perigee/apogee).
    static func moonGeocentricKm(jd: Double) -> SIMD3<Double> {
        let n = jd - 2451545.0
        let rad = Double.pi / 180
        let L = 218.316 + 13.176396 * n
        let M = (134.963 + 13.064993 * n) * rad
        let F = (93.272 + 13.229350 * n) * rad
        let D = (297.850 + 12.190749 * n) * rad
        let lambda = (L + 6.289 * sin(M) + 1.274 * sin(2 * D - M) + 0.658 * sin(2 * D)) * rad
        let beta = (5.128 * sin(F)) * rad
        let parallax = (0.9508 + 0.0518 * cos(M) + 0.0095 * cos(2 * D - M) + 0.0078 * cos(2 * D)) * rad
        let r = earthRadiusKm / sin(parallax)
        let eps = (23.439 - 0.0000004 * n) * rad
        let xe = r * cos(beta) * cos(lambda)
        let ye = r * cos(beta) * sin(lambda)
        let ze = r * sin(beta)
        return SIMD3(xe, cos(eps) * ye - sin(eps) * ze, sin(eps) * ye + cos(eps) * ze)
    }
}

/// A two-body orbit in scene units, advanced from the TLE's mean elements to a reference time with
/// J2 secular drift of node and perigee. Position `t` seconds after the reference is
/// `p * (cos E - e) + q * sin E`, with E from Kepler's equation for M = m0 + n·t.
/// The GPU swarm evaluates exactly this per vertex; `position(at:)` is its CPU twin (HUD + tests).
///
/// ponytail: mean elements + J2 secular rates instead of full SGP4 per object — within tens of km of
/// SGP4 for fresh TLEs, which is sub-pixel at this scale. SGP4Propagator is still here if a readout
/// ever needs mission-grade accuracy.
struct KeplerOrbit {
    let p: SIMD3<Double>     // a · (unit vector to perigee), scene units
    let q: SIMD3<Double>     // b · (unit vector 90° ahead in the orbit plane), scene units
    let e: Double
    let m0: Double           // mean anomaly at the reference time, radians in [0, 2π)
    let n: Double            // mean motion, rad/s
    let semiMajorAxisKm: Double
    let inclination: Double  // radians

    init?(_ s: SatelliteManager.Satellite, referenceJD jd: Double) {
        let n = s.meanMotion * 2 * .pi / 86400
        let e = s.eccentricity
        guard n > 0, e < 1 else { return nil }
        let a = pow(Astro.mu / (n * n), 1.0 / 3.0)
        guard a * (1 - e) > Astro.earthRadiusKm else { return nil }   // perigee underground: decayed/bad TLE

        let dt = (jd - s.epoch) * 86400
        let i = s.inclination
        let k = 1.5 * Astro.j2 * pow(Astro.earthRadiusKm / (a * (1 - e * e)), 2) * n
        let raan = s.raan - k * cos(i) * dt
        let argp = s.argumentOfPerigee + k * (2 - 2.5 * sin(i) * sin(i)) * dt
        let m = (s.meanAnomaly + n * dt).truncatingRemainder(dividingBy: 2 * .pi)

        let (cO, sO, cw, sw, ci, si) = (cos(raan), sin(raan), cos(argp), sin(argp), cos(i), sin(i))
        let pHat = SIMD3(cO * cw - sO * sw * ci, sO * cw + cO * sw * ci, sw * si)
        let qHat = SIMD3(-cO * sw - sO * cw * ci, -sO * sw + cO * cw * ci, cw * si)
        let aScene = a * Astro.sceneUnitsPerKm
        p = Astro.scene(pHat) * aScene
        q = Astro.scene(qHat) * (aScene * sqrt(1 - e * e))
        self.e = e
        m0 = m < 0 ? m + 2 * .pi : m
        self.n = n
        semiMajorAxisKm = a
        inclination = i
    }

    func eccentricAnomaly(at t: Double) -> Double {
        let m = (m0 + n * t).truncatingRemainder(dividingBy: 2 * .pi)
        var E = m + e * sin(m) * (1 + e * cos(m))
        for _ in 0..<5 { E -= (E - e * sin(E) - m) / (1 - e * cos(E)) }
        return E
    }

    func position(at t: Double) -> SIMD3<Double> {
        let E = eccentricAnomaly(at: t)
        return p * (cos(E) - e) + q * sin(E)
    }

    /// Altitude (km) and speed (km/s, vis-viva) at `t`.
    func telemetry(at t: Double) -> (altitudeKm: Double, speedKmS: Double) {
        let r = semiMajorAxisKm * (1 - e * cos(eccentricAnomaly(at: t)))
        return (r - Astro.earthRadiusKm, sqrt(Astro.mu * (2 / r - 1 / semiMajorAxisKm)))
    }
}
