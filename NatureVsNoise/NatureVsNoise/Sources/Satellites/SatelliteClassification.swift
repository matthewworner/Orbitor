import Foundation

/// Classification of satellite types for visual rendering
enum SatelliteClass: Equatable {
    case iss
    case starlink
    case notable(String)
    case activeSatellite
    case debris
    
    /// Display name for UI purposes
    var displayName: String {
        switch self {
        case .iss:
            return "International Space Station"
        case .starlink:
            return "Starlink"
        case .notable(let name):
            return name
        case .activeSatellite:
            return "Active Satellite"
        case .debris:
            return "Space Debris"
        }
    }
    
}

/// Known notable satellite name patterns for classification
enum NotableSatellitePatterns {
    /// Starlink name pattern
    static let starlinkPrefix = "STARLINK"
    
    /// Notable satellite patterns with their classifications
    static let notablePatterns: [(patterns: [String], classification: SatelliteClass)] = [
        (["HUBBLE", "HST"], .notable("Hubble Space Telescope")),
        (["TIANHE", "TIANGONG"], .notable("Tiangong Space Station")),
        (["GPS", "NAVSTAR"], .notable("GPS Satellite")),
        (["GOES"], .notable("Weather Satellite")),
        (["LANDSAT"], .notable("Earth Observation")),
        (["SENTINEL"], .notable("ESA Sentinel")),
        (["SUOMI"], .notable("Weather Satellite")),
        (["JAMES WEBB", "JWST"], .notable("James Webb Telescope")),
        (["TDRS"], .notable("TDRS Communications")),
        (["TESS"], .notable("TESS Telescope"))
    ]
    
    /// ISS modules are catalogued as "ISS (ZARYA)", "ISS (NAUKA)"… A bare substring match also caught
    /// SWISSCUBE, AISSAT and OUTPOST MISSION.
    static func isISS(name: String) -> Bool {
        let upper = name.uppercased()
        return upper.hasPrefix("ISS (") || upper.contains("ZARYA")
    }
    
    /// Check if name matches Starlink
    static func isStarlink(name: String) -> Bool {
        return name.uppercased().hasPrefix(starlinkPrefix)
    }
    
    /// Find notable satellite classification for name
    static func findNotable(name: String) -> SatelliteClass? {
        let upper = name.uppercased()
        for (patterns, classification) in notablePatterns {
            if patterns.contains(where: { upper.contains($0) }) {
                return classification
            }
        }
        return nil
    }
}

/// Classification engine for satellites
struct SatelliteClassifier {
    
    /// Classify a satellite based on its properties
    static func classify(name: String, isDebris: Bool, country: String) -> SatelliteClass {
        // Check for ISS first (highest priority)
        if NotableSatellitePatterns.isISS(name: name) {
            return .iss
        }
        
        // Check for other notable satellites
        if let notable = NotableSatellitePatterns.findNotable(name: name) {
            return notable
        }
        
        // Check for Starlink
        if NotableSatellitePatterns.isStarlink(name: name) {
            return .starlink
        }
        
        // Check for debris
        if isDebris {
            return .debris
        }
        
        // Default to active satellite
        return .activeSatellite
    }

}

