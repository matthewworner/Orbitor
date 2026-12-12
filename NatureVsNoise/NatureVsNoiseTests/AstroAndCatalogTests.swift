import XCTest
import simd
@testable import NatureVsNoise

/// The astronomy and catalog rules the 2026-12 render rebuild depends on: if any of these drift,
/// Earth faces the wrong way, the terminator is in the wrong place, the swarm is mis-placed, or
/// the HUD census lies.
final class AstroAndCatalogTests: XCTestCase {

    private func satellite(_ name: String, catalog: Int = 25544, meanMotion: Double = 15.5,
                           e: Double = 0.0005, incDeg: Double = 51.6, epoch: Double = 2461015.5) -> SatelliteManager.Satellite {
        SatelliteManager.Satellite(
            name: name, catalogNumber: catalog, classification: "U", internationalDesignator: "98067A",
            epoch: epoch, meanMotionFirstDerivative: 0, meanMotionSecondDerivative: 0, bStar: 0,
            ephemerisType: 0, elementSetNumber: 999, inclination: incDeg * .pi / 180, raan: 1.0,
            eccentricity: e, argumentOfPerigee: 0.5, meanAnomaly: 2.0, meanMotion: meanMotion,
            revolutionNumber: 1)
    }

    // MARK: Time

    func testTLEEpochToJulianDate() {
        XCTAssertEqual(SatelliteManager.julianDate(epochYear: 0, epochDay: 1.0), 2451544.5, accuracy: 1e-9)  // 2000-01-01 00:00
        XCTAssertEqual(SatelliteManager.julianDate(epochYear: 24, epochDay: 1.5), 2460311.0, accuracy: 1e-9) // 2024-01-01 12:00
        XCTAssertEqual(SatelliteManager.julianDate(epochYear: 99, epochDay: 1.0), 2451179.5, accuracy: 1e-9) // 1999-01-01 00:00
    }

    func testGMSTAtJ2000() {
        XCTAssertEqual(Astro.gmst(jd: 2451545.0) * 180 / .pi, 280.46061837, accuracy: 1e-6)
    }

    // MARK: Sun

    func testSunDeclinationAtSolsticesAndEquinox() {
        func declination(_ jd: Double) -> Double { asin(Astro.sunDirectionECI(jd: jd).z) * 180 / .pi }
        XCTAssertEqual(declination(2461213.0), 23.44, accuracy: 0.1)    // 2026-06-21
        XCTAssertEqual(declination(2461396.5), -23.44, accuracy: 0.1)   // 2026-12-21
        XCTAssertEqual(declination(2461120.1), 0, accuracy: 0.5)        // 2026-03-20 equinox
    }

    func testSceneAxesPutNorthUp() {
        XCTAssertEqual(Astro.scene(SIMD3(0, 0, 1)), SIMD3(0, 1, 0))
        XCTAssertEqual(Astro.scene(SIMD3(1, 0, 0)), SIMD3(1, 0, 0))
    }

    // MARK: Planets

    private func elongationDeg(_ p: Astro.Planet, _ jd: Double) -> Double {
        let g = simd_normalize(Astro.geocentric(p, jd: jd))
        return acos(simd_dot(g, Astro.sunDirectionECI(jd: jd))) * 180 / .pi
    }

    func testEphemerisAgreesWithSunAlmanac() {
        for jd in stride(from: 2460676.5, to: 2461400.5, by: 37.0) {
            let sun = simd_normalize(-Astro.heliocentric(nil, jd: jd))
            XCTAssertLessThan(acos(min(1, simd_dot(sun, Astro.sunDirectionECI(jd: jd)))) * 180 / .pi, 0.05)
        }
    }

    /// Opposition = planet's ecliptic longitude 180° from the Sun's (elongation itself is short of
    /// 180° by the planet's ecliptic latitude, a few degrees for Mars and Saturn).
    private func longitudeFromSunDeg(_ p: Astro.Planet, _ jd: Double) -> Double {
        func lon(_ v: SIMD3<Double>) -> Double {
            let eps = 23.4393 * Double.pi / 180
            return atan2(cos(eps) * v.y + sin(eps) * v.z, v.x) * 180 / .pi
        }
        let d = lon(Astro.geocentric(p, jd: jd)) - lon(Astro.sunDirectionECI(jd: jd))
        return (d + 720).truncatingRemainder(dividingBy: 360)
    }

    func testOppositionsLandOnTheirDates() {
        XCTAssertEqual(longitudeFromSunDeg(.mars, 2460691.5), 180, accuracy: 1.5)     // 2025-01-16
        XCTAssertEqual(longitudeFromSunDeg(.saturn, 2460939.5), 180, accuracy: 1.0)   // 2025-09-21
        XCTAssertEqual(longitudeFromSunDeg(.jupiter, 2461050.5), 180, accuracy: 1.0)  // 2026-01-10
    }

    func testInnerPlanetsStayNearTheSun() {
        for jd in stride(from: 2460676.5, to: 2461400.5, by: 3.0) {
            XCTAssertLessThan(elongationDeg(.venus, jd), 48)
            XCTAssertLessThan(elongationDeg(.mercury, jd), 28.5)
        }
    }

    func testMoonPhasesAndDistance() {
        func moonElong(_ jd: Double) -> (deg: Double, km: Double) {
            let m = Astro.moonGeocentricKm(jd: jd)
            let km = simd_length(m)
            let deg = acos(max(-1, min(1, simd_dot(m / km, Astro.sunDirectionECI(jd: jd))))) * 180 / .pi
            return (deg, km)
        }
        // Full Moon 2026-01-03 10:03 UTC (near perigee) & 2026-12-24 01:28 UTC
        let fullJan = moonElong(Astro.julianDate(Date(timeIntervalSince1970: 1767434580)))
        XCTAssertGreaterThan(fullJan.deg, 173)
        XCTAssertLessThan(fullJan.km, 370_000)

        let fullDec = moonElong(Astro.julianDate(Date(timeIntervalSince1970: 1798075680)))
        XCTAssertGreaterThan(fullDec.deg, 173)
        XCTAssertLessThan(fullDec.km, 366_000)

        // New Moon 2026-12-09 00:52 UTC (near apogee)
        let newDec = moonElong(Astro.julianDate(Date(timeIntervalSince1970: 1796777520)))
        XCTAssertLessThan(newDec.deg, 7)
        XCTAssertGreaterThan(newDec.km, 398_000)

        // Across a full year, distance stays within real perigee–apogee bounds
        for jd in stride(from: 2461041.5, to: 2461406.5, by: 2.0) {
            let km = simd_length(Astro.moonGeocentricKm(jd: jd))
            XCTAssertGreaterThan(km, 354_000)
            XCTAssertLessThan(km, 410_000)
        }
    }

    // MARK: Orbits

    func testISSLikeOrbitAltitudeSpeedAndPeriod() throws {
        let orbit = try XCTUnwrap(KeplerOrbit(satellite("ISS (ZARYA)"), referenceJD: 2461015.5))
        let t = orbit.telemetry(at: 0)
        XCTAssertEqual(t.altitudeKm, 420, accuracy: 25)
        XCTAssertEqual(t.speedKmS, 7.66, accuracy: 0.05)

        let period = 2 * Double.pi / orbit.n
        XCTAssertEqual(period / 60, 92.9, accuracy: 0.5)                 // 15.5 rev/day
        XCTAssertLessThan(simd_distance(orbit.position(at: 0), orbit.position(at: period)), 1e-6)
        let radiusKm = simd_length(orbit.position(at: 1234)) / Astro.sceneUnitsPerKm
        XCTAssertEqual(radiusKm, Astro.earthRadiusKm + t.altitudeKm, accuracy: 15)
        XCTAssertEqual(orbit.inclination * 180 / .pi, 51.6, accuracy: 1e-9)
    }

    func testKeplerSolverHandlesHighlyEccentricOrbits() throws {
        // Molniya-like: 2 rev/day, e = 0.72. Radius must stay between perigee and apogee.
        let orbit = try XCTUnwrap(KeplerOrbit(satellite("MOLNIYA 1-93", meanMotion: 2.006, e: 0.72, incDeg: 63.4),
                                              referenceJD: 2461015.5))
        let a = orbit.semiMajorAxisKm * Astro.sceneUnitsPerKm
        for k in 0..<200 {
            let r = simd_length(orbit.position(at: Double(k) * 217))
            XCTAssertGreaterThanOrEqual(r, a * (1 - 0.72) - 1e-6)
            XCTAssertLessThanOrEqual(r, a * (1 + 0.72) + 1e-6)
        }
    }

    func testDecayedOrbitIsSkipped() {
        // 17 rev/day puts perigee below the surface — not drawable.
        XCTAssertNil(KeplerOrbit(satellite("DECAYED", meanMotion: 17.5, e: 0.05), referenceJD: 2461015.5))
    }

    // MARK: Catalog rules

    func testOverlappingGroupsAreMergedByCatalogNumber() {
        let merged = SatelliteManager.uniqued([satellite("STARLINK-1007", catalog: 44713),
                                               satellite("STARLINK-1007", catalog: 44713),
                                               satellite("ISS (ZARYA)", catalog: 25544)])
        XCTAssertEqual(merged.map(\.catalogNumber), [44713, 25544])
    }

    func testCelesTrakDebrisNaming() {
        XCTAssertTrue(satellite("FENGYUN 1C DEB").isDebris)
        XCTAssertTrue(satellite("COSMOS 2251 DEB").isDebris)
        XCTAssertTrue(satellite("SL-16 R/B").isDebris)
        XCTAssertFalse(satellite("CAPELLA-14 (ACADIA-4)").isDebris)
        XCTAssertFalse(satellite("STARLINK-1007").isDebris)
    }

    // MARK: Catalog storage

    private func tempDir() throws -> URL {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: dir) }
        return dir
    }

    private func writeGroups(_ groups: [String: String], to url: URL) throws {
        try JSONSerialization.data(withJSONObject: ["data": groups, "timestamp": 0, "version": 2]).write(to: url)
    }

    func testStoredGroupsFillGapsFromTheSnapshot() throws {
        // A download that only got the small groups must not erase Starlink.
        let dir = try tempDir()
        let seed = dir.appendingPathComponent("seed.json")
        try writeGroups(["starlink": "OLD STARLINK", "stations": "OLD STATIONS"], to: seed)
        try writeGroups(["stations": "NEW STATIONS", "cosmos_debris": "NEW DEBRIS"], to: dir.appendingPathComponent("tle_data.json"))
        let stored = TLEFetcher(cacheDirectory: dir, seedFile: seed).storedGroups()
        XCTAssertEqual(stored, ["starlink": "OLD STARLINK", "stations": "NEW STATIONS", "cosmos_debris": "NEW DEBRIS"])
    }

    func testStoredDateIsTheNewestDownload() throws {
        // The HUD's "catalogue updated … ago" comes from this.
        let dir = try tempDir()
        let seed = dir.appendingPathComponent("seed.json")
        try JSONSerialization.data(withJSONObject: ["data": ["a": "x"], "timestamp": 1000.0]).write(to: seed)
        let fetcher = TLEFetcher(cacheDirectory: dir, seedFile: seed)
        _ = fetcher.storedGroups()
        XCTAssertTrue(fetcher.isUsingBundledOnly)
        XCTAssertEqual(fetcher.storedDate, Date(timeIntervalSince1970: 1000))
        try JSONSerialization.data(withJSONObject: ["data": ["b": "y"], "timestamp": 5000.0])
            .write(to: dir.appendingPathComponent("tle_data.json"))
        _ = fetcher.storedGroups()
        XCTAssertFalse(fetcher.isUsingBundledOnly)
        XCTAssertEqual(fetcher.storedDate, Date(timeIntervalSince1970: 5000))
    }

    func testEarthHidesOnlyWhatIsBehindIt() {
        let eye = SIMD3<Double>(0, 0, 20)
        XCTAssertTrue(Astro.hiddenByEarth(SIMD3(0, 0, -13), from: eye))    // straight behind Earth
        XCTAssertFalse(Astro.hiddenByEarth(SIMD3(13, 0, -1), from: eye))   // off to the side
        XCTAssertFalse(Astro.hiddenByEarth(SIMD3(0, 0, 10), from: eye))    // between the camera and Earth
    }

    func testOneDownloadPerTwoHoursAcrossProcesses() throws {
        let dir = try tempDir()
        let now = Date()
        XCTAssertTrue(TLEFetcher(cacheDirectory: dir).claimFetchSlot(now: now))
        XCTAssertFalse(TLEFetcher(cacheDirectory: dir).claimFetchSlot(now: now.addingTimeInterval(3600)))   // another process, 1 h on
        XCTAssertTrue(TLEFetcher(cacheDirectory: dir).claimFetchSlot(now: now.addingTimeInterval(2 * 3600 + 1)))
    }

    func testSatcatKeepsOnlyObjectsStillInOrbit() throws {
        let csv = """
        OBJECT_NAME,OBJECT_ID,NORAD_CAT_ID,OBJECT_TYPE,OPS_STATUS_CODE,OWNER,LAUNCH_DATE,LAUNCH_SITE,DECAY_DATE,PERIOD,INCLINATION,APOGEE,PERIGEE,RCS,DATA_STATUS_CODE,ORBIT_CENTER,ORBIT_TYPE
        VANGUARD 1,1958-002B,5,PAY,,US,1958-03-17,AFETR,,132.7,34.24,3819,651,0.1,,EA,ORB
        SPUTNIK 1,1957-001B,2,PAY,D,CIS,1957-10-04,TYMSC,1958-01-03,96.1,65.10,1080,64,,,EA,IMP
        "OBJECT A, B",2020-001A,90001,DEB,,PRC,2020-01-01,XSC,,95,98.0,820,780,,,EA,ORB
        NO ELEMENTS,2021-001A,90002,PAY,+,US,2021-01-01,AFETR,,,,,,,NCE,EA,ORB
        LUNAR THING,2022-001A,90003,PAY,+,US,2022-01-01,AFETR,,,1.0,100,100,,,MO,ORB
        """ + String(repeating: "\nFILL,2000-001A,99999,DEB,,US,2000-01-01,X,,95,50.0,700,690,,,EA,ORB", count: 1000)
        let lines = try XCTUnwrap(TLEFetcher.compactSatcat(csv)).split(separator: "\n")
        XCTAssertEqual(lines.first, "5,PAY,,34.24,3819,651,VANGUARD 1")
        XCTAssertEqual(lines[1], "90001,DEB,,98.0,820,780,OBJECT A, B")          // decayed, no-elements, lunar dropped
        XCTAssertNil(TLEFetcher.compactSatcat("<html>rate limited</html>"))
    }

    func testCatalogPlacedObjectsSitInTheirRealShell() throws {
        let satcat = "5,PAY,,34.24,3819,651,VANGUARD 1\n25544,PAY,+,51.6,422,418,ISS (ZARYA)\n90001,PAY,+,53.0,550,540,LIVE SAT"
        let placed = SatelliteManager.approximateSatellites(satcat: satcat, excluding: [25544])
        XCTAssertEqual(placed.map(\.catalogNumber), [5, 90001])                  // published orbits win
        XCTAssertTrue(placed.allSatisfy(\.isApproximate))
        XCTAssertEqual(placed.map(\.isDefunct), [true, false])                   // dead vs operational payload

        let vanguard = try XCTUnwrap(KeplerOrbit(placed[0], referenceJD: 2461015.5))
        for k in 0..<50 {
            let altitudeKm = simd_length(vanguard.position(at: Double(k) * 160)) / Astro.sceneUnitsPerKm - Astro.earthRadiusKm
            XCTAssertGreaterThanOrEqual(altitudeKm, 651 - 1); XCTAssertLessThanOrEqual(altitudeKm, 3819 + 1)
        }
        XCTAssertEqual(vanguard.inclination * 180 / .pi, 34.24, accuracy: 1e-9)
        XCTAssertEqual(2 * .pi / vanguard.n / 60, 132.7, accuracy: 1.5)          // SATCAT period, from apogee/perigee
        let again = SatelliteManager.approximateSatellites(satcat: satcat, excluding: [25544])
        XCTAssertEqual(again[0].raan, placed[0].raan)                            // same place every run
    }

    func testISSMatchesModulesOnly() {
        XCTAssertTrue(NotableSatellitePatterns.isISS(name: "ISS (ZARYA)"))
        XCTAssertTrue(NotableSatellitePatterns.isISS(name: "ISS (NAUKA)"))
        XCTAssertFalse(NotableSatellitePatterns.isISS(name: "SWISSCUBE"))
        XCTAssertFalse(NotableSatellitePatterns.isISS(name: "AISSAT 4"))
        XCTAssertFalse(NotableSatellitePatterns.isISS(name: "OUTPOST MISSION 2"))
    }

    func testDebrisPrecedenceAndCommercialHubbleExclusion() {
        XCTAssertEqual(SatelliteClassifier.classify(name: "STARLINK-1234 DEB", isDebris: true, country: "US"), .debris)
        XCTAssertEqual(SatelliteClassifier.classify(name: "HST", isDebris: false, country: "US"), .notable("Hubble Space Telescope"))
        XCTAssertEqual(SatelliteClassifier.classify(name: "HUBBLE SPACE TELESCOPE", isDebris: false, country: "US"), .notable("Hubble Space Telescope"))
        XCTAssertEqual(SatelliteClassifier.classify(name: "HUBBLE 6", isDebris: false, country: "US"), .activeSatellite)
        XCTAssertEqual(SatelliteClassifier.classify(name: "LEMUR-2-HUBBLE-4", isDebris: false, country: "US"), .activeSatellite)
        XCTAssertEqual(SatelliteClassifier.classify(name: "SUOMI NPP", isDebris: false, country: "US"), .notable("Weather Satellite"))
        XCTAssertEqual(SatelliteClassifier.classify(name: "SUOMI-100", isDebris: false, country: "FI"), .activeSatellite)
    }
}
