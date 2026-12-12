import SceneKit
import ImageIO

/// Texture-quality helper shared by Earth, the Moon and the planets.
enum PlanetFactory {

    /// Mipmapping + anisotropic filtering on every texture slot. Without it the 8K maps shimmer
    /// while rotating and turn muddy at grazing angles near the limb.
    static func applyHighQualityFiltering(to material: SCNMaterial) {
        let slots: [SCNMaterialProperty] = [
            material.diffuse, material.normal, material.roughness, material.metalness,
            material.emission, material.specular, material.transparent, material.ambientOcclusion
        ]
        for slot in slots {
            slot.mipFilter = .linear
            slot.magnificationFilter = .linear
            slot.minificationFilter = .linear
            slot.maxAnisotropy = 16
            slot.wrapS = .repeat
            slot.wrapT = .repeat
        }
    }
}

/// The Moon and the other seven planets, where they really are in Earth's sky.
///
/// Planet bearings come from `Astro.geocentric` (JPL mean elements) and the Moon from
/// `Astro.moonGeocentricKm` (Astronomical Almanac), so each world sits on its true line of sight
/// and is lit from its own true Sun direction (a crescent Venus or waxing crescent Moon shows its
/// real phase). The Moon is tidally locked with its near side facing Earth; planet poles use IAU
/// orientations, so Saturn's rings open and close as they really do. Distance and size use a display
/// scale — at true scale every world would be sub-pixel.
final class Planets {
    enum World: Equatable {
        case moon
        case planet(Astro.Planet)

        var displayName: String {
            switch self {
            case .moon: return "Moon"
            case .planet(let p): return "\(p)".capitalized
            }
        }
    }

    struct Body {
        let world: World
        let framingRadius: Double     // display radius including rings, for the camera
        let hours: Double             // sidereal rotation; 0 = tidally locked, negative = retrograde
        let node: SCNNode
        let spin: SCNNode
        let materials: [SCNMaterial]

        /// True distance from Earth in km at `jd`.
        func distanceKm(at jd: Double) -> Double {
            switch world {
            case .moon: return simd_length(Astro.moonGeocentricKm(jd: jd))
            case .planet(let p): return simd_length(Astro.geocentric(p, jd: jd)) * Astro.kmPerAU
            }
        }
    }

    let node = SCNNode()
    private(set) var bodies: [Body] = []

    /// Display distance for the Moon in scene units (outside GEO at 13.2 and the wide camera at 36,
    /// closer than Venus at ~63–120).
    static let moonDisplayDistance = 56.0

    /// In featuring order: world, texture, display radius, rotation (h), IAU north pole RA/Dec (°), rings.
    private static let specs: [(World, String, Double, Double, Double, Double, Bool)] = [
        (.planet(.jupiter), "jupiter_8k", 9.0, 9.925, 268.06, 64.50, false),
        (.planet(.saturn), "saturn_8k", 7.6, 10.656, 40.59, 83.54, true),
        (.moon, "moon_2k", 1.65, 0.0, 0.0, 90.0, false),
        (.planet(.mars), "mars_8k", 2.6, 24.62, 317.68, 52.89, false),
        (.planet(.venus), "venus_8k", 3.2, -5832.5, 272.76, 67.16, false),
        (.planet(.uranus), "uranus_8k", 4.6, -17.24, 257.31, -15.18, false),
        (.planet(.neptune), "neptune_8k", 4.4, 16.11, 299.36, 43.46, false),
        (.planet(.mercury), "mercury_8k", 1.6, 1407.6, 281.01, 61.41, false),
    ]

    init(bundle: Bundle) {
        node.name = "Planets"
        let rad = Double.pi / 180
        for (world, texture, radius, hours, ra, dec, hasRings) in Self.specs {
            let texImage = Self.image(texture, bundle: bundle)
                ?? (texture == "moon_2k" ? Self.image("moon_8k", bundle: bundle) : nil)
            let shader = (world == .moon) ? Self.moonShader : Self.sphereShader
            let material = Self.material(texImage, shader: shader)
            let sphere = SCNSphere(radius: radius)
            sphere.segmentCount = 96
            sphere.materials = [material]
            let spin = SCNNode(geometry: sphere)

            let tilt = SCNNode()
            if case .planet = world {
                let pole = Astro.scene(SIMD3(cos(dec * rad) * cos(ra * rad), cos(dec * rad) * sin(ra * rad), sin(dec * rad)))
                tilt.simdOrientation = simd_quatf(from: SIMD3(0, 1, 0), to: SIMD3<Float>(pole))
            }
            tilt.addChildNode(spin)

            var materials = [material]
            var framing = radius
            if hasRings {
                let rings = Self.rings(inner: radius * 1.24, outer: radius * 2.27,
                                       image: Self.image("saturn_rings_16k", bundle: bundle))
                tilt.addChildNode(rings)
                materials += rings.geometry?.materials ?? []
                framing = radius * 2.27
            }

            let body = SCNNode()
            body.name = world.displayName
            body.addChildNode(tilt)
            node.addChildNode(body)
            bodies.append(Body(world: world, framingRadius: framing, hours: hours, node: body, spin: spin,
                               materials: materials))
        }
    }

    /// Place, light and orient the Moon and every planet for simulated date `jd`.
    func update(jd: Double) {
        let earth = Astro.heliocentric(nil, jd: jd)
        let sunFromEarth = SIMD3<Float>(Astro.scene(Astro.sunDirectionECI(jd: jd)))
        let days = jd - 2451545.0
        for b in bodies {
            switch b.world {
            case .moon:
                let moonKm = Astro.moonGeocentricKm(jd: jd)
                let dir = Astro.scene(simd_normalize(moonKm))
                b.node.simdPosition = SIMD3<Float>(dir * Self.moonDisplayDistance)
                // Tidally locked: SCNSphere maps texture centre (u = 0.5, lunar near side) to +Z.
                b.node.simdLook(at: .zero, up: SIMD3(0, 1, 0), localFront: SIMD3(0, 0, 1))
                let sunDir = SCNVector3(sunFromEarth.x, sunFromEarth.y, sunFromEarth.z)
                for m in b.materials { m.setValue(sunDir, forKey: "sunDir") }
            case .planet(let p):
                let helio = Astro.heliocentric(p, jd: jd)
                b.node.simdPosition = SIMD3<Float>(Self.displayPosition(helio - earth))
                let toSun = SIMD3<Float>(Astro.scene(simd_normalize(-helio)))
                let sunDir = SCNVector3(toSun.x, toSun.y, toSun.z)
                for m in b.materials { m.setValue(sunDir, forKey: "sunDir") }
                let turns = (days * 24 / b.hours).truncatingRemainder(dividingBy: 1)
                b.spin.simdEulerAngles = SIMD3(0, Float(turns * 2 * .pi), 0)
            }
        }
    }

    /// Geocentric AU → scene units: true bearing, compressed distance (Venus at its closest ≈ 63,
    /// Jupiter ≈ 220, Neptune ≈ 460; the Sun is drawn at 900).
    static func displayPosition(_ geocentricAU: SIMD3<Double>) -> SIMD3<Double> {
        let d = simd_length(geocentricAU)
        return Astro.scene(geocentricAU / d) * 110 * pow(d, 0.42)
    }

    /// The world for camera loop `n`: cycles the ones far enough from the Sun to frame without glare.
    func featured(loop n: Int, sun: SIMD3<Double>) -> Body? {
        let clear = bodies.filter { simd_dot(simd_normalize(SIMD3<Double>($0.node.simdPosition)), sun) < cos(25 * Double.pi / 180) }
        let pool = clear.isEmpty ? bodies : clear
        return pool.isEmpty ? nil : pool[((n % pool.count) + pool.count) % pool.count]
    }

    // MARK: - Materials

    /// Lit by the body's own Sun direction, not the scene light (which points from Earth's Sun).
    private static let sphereShader = """
    #pragma arguments
    float3 sunDir;
    #pragma body
    float3 L = normalize((scn_frame.viewTransform * float4(sunDir, 0.0)).xyz);
    float ndl = dot(_surface.normal, L);
    _surface.diffuse.rgb *= smoothstep(-0.05, 0.15, ndl) * (0.45 + 0.55 * saturate(ndl));
    """

    /// Same solar phase lighting as the planets, plus a subtle Earthshine floor so the unlit side
    /// of a crescent Moon remains faintly visible against space.
    private static let moonShader = """
    #pragma arguments
    float3 sunDir;
    #pragma body
    float3 L = normalize((scn_frame.viewTransform * float4(sunDir, 0.0)).xyz);
    float ndl = dot(_surface.normal, L);
    float sunlit = smoothstep(-0.05, 0.15, ndl) * (0.45 + 0.55 * saturate(ndl));
    _surface.diffuse.rgb *= 0.035 + 0.965 * sunlit;
    """

    /// Rings scatter light from either face; dim when the Sun is edge-on to them.
    private static let ringShader = """
    #pragma arguments
    float3 sunDir;
    #pragma body
    float3 L = normalize((scn_frame.viewTransform * float4(sunDir, 0.0)).xyz);
    _surface.diffuse.rgb *= 0.12 + 0.88 * sqrt(abs(dot(_surface.normal, L)));
    """

    private static func material(_ image: CGImage?, shader: String) -> SCNMaterial {
        let m = SCNMaterial()
        m.lightingModel = .constant
        m.diffuse.contents = image ?? NSColor(white: 0.6, alpha: 1)
        m.shaderModifiers = [.surface: shader]
        m.setValue(SCNVector3(1, 0, 0), forKey: "sunDir")
        PlanetFactory.applyHighQualityFiltering(to: m)
        return m
    }

    /// Flat annulus; the ring texture is a radial strip, u = inner → outer edge.
    private static func rings(inner: Double, outer: Double, image: CGImage?) -> SCNNode {
        let n = 192
        var vertices: [SCNVector3] = [], normals: [SCNVector3] = [], uvs: [CGPoint] = [], indices: [UInt16] = []
        for k in 0...n {
            let a = Double(k) / Double(n) * 2 * .pi
            vertices += [SCNVector3(inner * cos(a), 0, inner * sin(a)), SCNVector3(outer * cos(a), 0, outer * sin(a))]
            normals += [SCNVector3(0, 1, 0), SCNVector3(0, 1, 0)]
            uvs += [CGPoint(x: 0, y: 0.5), CGPoint(x: 1, y: 0.5)]
        }
        for k in 0..<n {
            let i = UInt16(2 * k)
            indices += [i, i + 1, i + 2, i + 1, i + 3, i + 2]
        }
        let geometry = SCNGeometry(sources: [SCNGeometrySource(vertices: vertices), SCNGeometrySource(normals: normals),
                                             SCNGeometrySource(textureCoordinates: uvs)],
                                   elements: [SCNGeometryElement(indices: indices, primitiveType: .triangles)])
        let m = material(image, shader: ringShader)
        m.isDoubleSided = true
        m.diffuse.wrapS = .clamp
        geometry.materials = [m]
        let node = SCNNode(geometry: geometry)
        node.name = "Rings"
        return node
    }

    /// Worlds are at most a few hundred pixels across: a 2K decode is plenty and keeps eight maps
    /// at ~70 MB of GPU memory instead of ~1.4 GB for the 8K originals.
    private static func image(_ name: String, bundle: Bundle) -> CGImage? {
        guard let url = bundle.url(forResource: name, withExtension: "jpg") ?? bundle.url(forResource: name, withExtension: "png"),
              let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        return CGImageSourceCreateThumbnailAtIndex(source, 0, [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceThumbnailMaxPixelSize: 2048,
        ] as CFDictionary)
    }
}
