import SceneKit
import ImageIO

/// Texture-quality helper shared by Earth and the planets.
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

/// The other seven planets, where they really are in Earth's sky.
///
/// Bearings come from `Astro.geocentric` (JPL mean elements), so each planet sits on its true line
/// of sight — strung along the ecliptic, Venus and Mercury never far from the Sun — and each is lit
/// from its own true Sun direction, so phases are right (a crescent Venus is a crescent). Poles use
/// the IAU orientations, so Saturn's rings open and close as they really do. Distance and size are
/// a display scale — at true scale every planet would be sub-pixel: distance ∝ AU^0.42, radii
/// picked to read on screen.
final class Planets {
    struct Body {
        let planet: Astro.Planet
        let framingRadius: Double     // display radius including rings, for the camera
        let hours: Double             // sidereal rotation; negative = retrograde
        let node: SCNNode
        let spin: SCNNode
        let materials: [SCNMaterial]
    }

    let node = SCNNode()
    private(set) var bodies: [Body] = []

    /// In featuring order: texture, display radius, rotation (h), IAU north pole RA/Dec (°), rings.
    private static let specs: [(Astro.Planet, String, Double, Double, Double, Double, Bool)] = [
        (.jupiter, "jupiter_8k", 9.0, 9.925, 268.06, 64.50, false),
        (.saturn, "saturn_8k", 7.6, 10.656, 40.59, 83.54, true),
        (.mars, "mars_8k", 2.6, 24.62, 317.68, 52.89, false),
        (.venus, "venus_8k", 3.2, -5832.5, 272.76, 67.16, false),
        (.uranus, "uranus_8k", 4.6, -17.24, 257.31, -15.18, false),
        (.neptune, "neptune_8k", 4.4, 16.11, 299.36, 43.46, false),
        (.mercury, "mercury_8k", 1.6, 1407.6, 281.01, 61.41, false),
    ]

    init(bundle: Bundle) {
        node.name = "Planets"
        let rad = Double.pi / 180
        for (planet, texture, radius, hours, ra, dec, hasRings) in Self.specs {
            let material = Self.material(Self.image(texture, bundle: bundle), shader: Self.sphereShader)
            let sphere = SCNSphere(radius: radius)
            sphere.segmentCount = 96
            sphere.materials = [material]
            let spin = SCNNode(geometry: sphere)

            let pole = Astro.scene(SIMD3(cos(dec * rad) * cos(ra * rad), cos(dec * rad) * sin(ra * rad), sin(dec * rad)))
            let tilt = SCNNode()
            tilt.simdOrientation = simd_quatf(from: SIMD3(0, 1, 0), to: SIMD3<Float>(pole))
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
            body.name = "\(planet)".capitalized
            body.addChildNode(tilt)
            node.addChildNode(body)
            bodies.append(Body(planet: planet, framingRadius: framing, hours: hours, node: body, spin: spin,
                               materials: materials))
        }
    }

    /// Place, light and spin every planet for simulated date `jd`.
    func update(jd: Double) {
        let earth = Astro.heliocentric(nil, jd: jd)
        let days = jd - 2451545.0
        for b in bodies {
            let helio = Astro.heliocentric(b.planet, jd: jd)
            b.node.simdPosition = SIMD3<Float>(Self.displayPosition(helio - earth))
            let toSun = SIMD3<Float>(Astro.scene(simd_normalize(-helio)))
            let sunDir = SCNVector3(toSun.x, toSun.y, toSun.z)
            for m in b.materials { m.setValue(sunDir, forKey: "sunDir") }
            let turns = (days * 24 / b.hours).truncatingRemainder(dividingBy: 1)
            b.spin.simdEulerAngles = SIMD3(0, Float(turns * 2 * .pi), 0)
        }
    }

    /// Geocentric AU → scene units: true bearing, compressed distance (Venus at its closest ≈ 63,
    /// Jupiter ≈ 220, Neptune ≈ 460; the Sun is drawn at 900).
    static func displayPosition(_ geocentricAU: SIMD3<Double>) -> SIMD3<Double> {
        let d = simd_length(geocentricAU)
        return Astro.scene(geocentricAU / d) * 110 * pow(d, 0.42)
    }

    /// The planet for camera loop `n`: cycles the ones far enough from the Sun to frame without glare.
    func featured(loop n: Int, sun: SIMD3<Double>) -> Body? {
        let clear = bodies.filter { simd_dot(simd_normalize(SIMD3<Double>($0.node.simdPosition)), sun) < cos(25 * Double.pi / 180) }
        let pool = clear.isEmpty ? bodies : clear
        return pool.isEmpty ? nil : pool[((n % pool.count) + pool.count) % pool.count]
    }

    // MARK: - Materials

    /// Lit by the planet's own Sun direction, not the scene light (which points from Earth's Sun).
    private static let sphereShader = """
    #pragma arguments
    float3 sunDir;
    #pragma body
    float3 L = normalize((scn_frame.viewTransform * float4(sunDir, 0.0)).xyz);
    float ndl = dot(_surface.normal, L);
    _surface.diffuse.rgb *= smoothstep(-0.05, 0.15, ndl) * (0.45 + 0.55 * saturate(ndl));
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

    /// Planets are at most a few hundred pixels across: a 2K decode is plenty and keeps seven maps
    /// at ~60 MB of GPU memory instead of ~1.2 GB for the 8K originals.
    private static func image(_ name: String, bundle: Bundle) -> CGImage? {
        guard let url = bundle.url(forResource: name, withExtension: "jpg") ?? bundle.url(forResource: name, withExtension: "png"),
              let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        return CGImageSourceCreateThumbnailAtIndex(source, 0, [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceThumbnailMaxPixelSize: 2048,
        ] as CFDictionary)
    }
}
