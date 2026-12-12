import SceneKit

/// The whole tracked catalog as one GPU point cloud.
///
/// Every vertex carries a two-body orbit (`KeplerOrbit`); a Metal geometry shader modifier solves
/// Kepler's equation per vertex each frame, so ~18k objects move smoothly at display rate while the
/// CPU only sets two uniforms. Each object is two vertices — its position now and `trailSeconds` of
/// simulated time ago — drawn as a dot plus a fading streak, so the swarm visibly flows (and faster
/// orbits draw longer streaks). Geometry is rebuilt when the catalog changes (hourly fetch), never
/// per tick — per-tick geometry churn is what leaked 23 GB in June.
///
/// Shader modifiers here are Metal syntax on purpose: GLSL modifiers compile to the magenta error
/// shader on this SDK (docs/VISUAL_OVERHAUL.md).
final class SatelliteRenderer {

    let node = SCNNode()
    private let lock = NSLock()
    /// Simulated JD the orbits were advanced to; the shader's `simTime` counts seconds from here.
    private var _referenceJD: Double = 0
    var referenceJD: Double { lock.withLock { _referenceJD } }
    private(set) var renderedCount = 0
    /// ISS (ZARYA) orbit, for the HUD readout and the highlighted path.
    private var _iss: KeplerOrbit?
    var iss: KeplerOrbit? { lock.withLock { _iss } }

    private var materials: [SCNMaterial] = []

    /// Simulated seconds of motion each streak covers (LEO: ~380 km; GEO: ~150 km). 150 s read as a
    /// wire mesh over the globe, not motion.
    static let trailSeconds = 50.0

    /// Per class: colour (the HUD legend's own), point size in scene units, screen-space radius clamp
    /// in points (SceneKit takes pixels — scaled by the display's backing scale at build), HDR boost
    /// (>1 lets bloom pick the object up), and streak brightness relative to the dot.
    private struct Style { let size: CGFloat; let minRadius: CGFloat; let maxRadius: CGFloat; let boost: CGFloat; let streak: CGFloat }
    private static func style(_ c: SatelliteClass) -> Style {
        switch c {
        case .debris:          return Style(size: 0.010, minRadius: 0.6, maxRadius: 2.0, boost: 1.0, streak: 0.3)
        case .starlink:        return Style(size: 0.012, minRadius: 0.65, maxRadius: 2.5, boost: 1.1, streak: 0.35)
        case .activeSatellite: return Style(size: 0.014, minRadius: 0.75, maxRadius: 3.0, boost: 1.3, streak: 0.4)
        case .notable:         return Style(size: 0.030, minRadius: 1.5, maxRadius: 4.5, boost: 2.2, streak: 0.5)
        case .iss:             return Style(size: 0.050, minRadius: 2.6, maxRadius: 6.5, boost: 4.0, streak: 0.7)
        }
    }

    init() {
        node.name = "Satellites"
    }

    // MARK: - Build

    func rebuild(_ satellites: [SatelliteManager.Satellite],
                 classify: (SatelliteManager.Satellite) -> SatelliteClass,
                 referenceJD jd: Double,
                 pixelScale: CGFloat) {
        var foundISS: KeplerOrbit?

        var normals: [SIMD3<Float>] = [], tangents: [SIMD4<Float>] = [], uvs: [SIMD2<Float>] = []
        var lags: [SIMD4<Float>] = []                                        // colour.x: 0 = now, 1 = tail
        var groups: [Int: (cls: SatelliteClass, heads: [UInt32], streaks: [UInt32])] = [:]   // by draw order
        var maxReach: Double = 30

        for sat in satellites {
            guard let orbit = KeplerOrbit(sat, referenceJD: jd) else { continue }
            let cls = classify(sat)
            if sat.name.uppercased().contains("ZARYA") { foundISS = orbit }
            let head = UInt32(normals.count)
            for lag: Float in [0, 1] {
                normals.append(SIMD3<Float>(orbit.p))
                tangents.append(SIMD4<Float>(SIMD3<Float>(orbit.q), Float(orbit.e)))
                uvs.append(SIMD2<Float>(Float(orbit.m0), Float(orbit.n)))
                lags.append(SIMD4(lag, 0, 0, 1))
            }
            let order = Self.drawOrder(cls)
            groups[order, default: (cls, [], [])].heads.append(head)
            groups[order]!.streaks += [head, head + 1]
            maxReach = max(maxReach, simd_length(orbit.p) * (1 + orbit.e) + simd_length(orbit.q))
        }
        renderedCount = normals.count / 2
        guard renderedCount > 0 else {
            lock.withLock {
                _referenceJD = jd
                _iss = nil
                materials = []
            }
            node.geometry = nil
            return
        }

        // Positions only feed SceneKit's bounds; the shader overwrites them. The colour source carries
        // each vertex's lag in; the shader writes sunlit/shadowed brightness out.
        let positions = normals.map { SCNVector3($0.x, $0.y, $0.z) }
        let sources = [
            SCNGeometrySource(vertices: positions),
            Self.source(normals, .normal, components: 3),
            Self.source(tangents, .tangent, components: 4),
            Self.source(uvs, .texcoord, components: 2),
            Self.source(lags, .color, components: 4),
        ]

        var elements: [SCNGeometryElement] = []
        var newMaterials: [SCNMaterial] = []
        for order in groups.keys.sorted() {
            let (cls, heads, streaks) = groups[order]!
            let style = Self.style(cls)
            elements.append(SCNGeometryElement(indices: streaks, primitiveType: .line))
            newMaterials.append(Self.material(color: cls.hudColor, boost: style.boost * style.streak))
            let dots = SCNGeometryElement(indices: heads, primitiveType: .point)
            dots.pointSize = style.size
            dots.minimumPointScreenSpaceRadius = style.minRadius * pixelScale
            dots.maximumPointScreenSpaceRadius = style.maxRadius * pixelScale
            elements.append(dots)
            newMaterials.append(Self.material(color: cls.hudColor, boost: style.boost))
        }

        let geometry = SCNGeometry(sources: sources, elements: elements)
        geometry.materials = newMaterials
        let r = Float(min(maxReach, 400))
        geometry.boundingBox = (SCNVector3(-r, -r, -r), SCNVector3(r, r, r))
        lock.withLock {
            _referenceJD = jd
            _iss = foundISS
            materials = newMaterials
        }
        node.geometry = geometry
        node.childNodes.forEach { $0.removeFromParentNode() }
        if let foundISS { node.addChildNode(Self.orbitPath(foundISS, color: SatelliteClass.iss.hudColor)) }
    }

    /// Debris first, ISS last, so the brightest objects draw on top.
    private static func drawOrder(_ c: SatelliteClass) -> Int {
        switch c {
        case .debris: return 0
        case .starlink: return 1
        case .activeSatellite: return 2
        case .notable: return 3
        case .iss: return 4
        }
    }

    // MARK: - Per frame

    /// `simJD` is the simulated date; `sun` the unit vector to the Sun in scene space.
    func update(simJD: Double, sun: SIMD3<Float>) {
        let (refJD, mats) = lock.withLock { (_referenceJD, materials) }
        let t = NSNumber(value: Float((simJD - refJD) * 86400))
        let s = SCNVector3(sun.x, sun.y, sun.z)
        for m in mats {
            m.setValue(t, forKey: "simTime")
            m.setValue(s, forKey: "sunDir")
        }
    }

    /// Seconds of simulated time since `referenceJD` (for CPU-side readouts that must match the dots).
    func simSeconds(at simJD: Double) -> Double { (simJD - referenceJD) * 86400 }

    // MARK: - Materials

    private static let orbitShader = """
    #pragma arguments
    float simTime;
    float3 sunDir;
    #pragma body
    float3 P = _geometry.normal;
    float4 Qe = _geometry.tangent;
    float e = Qe.w;
    float lag = _geometry.color.x;
    float t = simTime - lag * \(trailSeconds);
    float M = fmod(_geometry.texcoords[0].x + _geometry.texcoords[0].y * t, 6.2831853);
    float E = M + e * sin(M) * (1.0 + e * cos(M));
    for (int k = 0; k < 5; k++) { E = E - (E - e * sin(E) - M) / (1.0 - e * cos(E)); }
    float3 p = P * (cos(E) - e) + Qe.xyz * sin(E);
    _geometry.position = float4(p, 1.0);
    // Satellites shine by reflected sunlight: dim the ones inside Earth's shadow cylinder.
    float d = dot(p, sunDir);
    float rPerp = length(p - d * sunDir);
    float lit = d > 0.0 ? 1.0 : smoothstep(1.97, 2.08, rPerp);
    _geometry.color = float4(float3(mix(0.22, 1.0, lit) * (1.0 - lag)), 1.0);   // streaks fade to the tail
    """

    private static func material(color: NSColor, boost: CGFloat) -> SCNMaterial {
        let m = SCNMaterial()
        m.lightingModel = .constant
        m.diffuse.contents = color
        m.diffuse.intensity = boost
        m.blendMode = .add
        m.writesToDepthBuffer = false
        m.shaderModifiers = [.geometry: orbitShader]
        m.setValue(NSNumber(value: 0), forKey: "simTime")
        m.setValue(SCNVector3(1, 0, 0), forKey: "sunDir")
        return m
    }

    /// Faint ring along the ISS orbit so the eye can follow the one object everyone knows.
    private static func orbitPath(_ orbit: KeplerOrbit, color: NSColor) -> SCNNode {
        let steps = 256
        let points = (0..<steps).map { k -> SCNVector3 in
            let E = Double(k) / Double(steps) * 2 * .pi
            let v = orbit.p * (cos(E) - orbit.e) + orbit.q * sin(E)
            return SCNVector3(v.x, v.y, v.z)
        }
        let indices = (0..<steps).flatMap { [UInt16($0), UInt16(($0 + 1) % steps)] }
        let geometry = SCNGeometry(sources: [SCNGeometrySource(vertices: points)],
                                   elements: [SCNGeometryElement(indices: indices, primitiveType: .line)])
        let m = SCNMaterial()
        m.lightingModel = .constant
        m.diffuse.contents = color.withAlphaComponent(0.22)
        m.blendMode = .add
        m.writesToDepthBuffer = false
        geometry.materials = [m]
        let path = SCNNode(geometry: geometry)
        path.name = "ISS_Orbit"
        return path
    }

    private static func source<T>(_ values: [T], _ semantic: SCNGeometrySource.Semantic, components: Int) -> SCNGeometrySource {
        let stride = MemoryLayout<T>.stride
        let data = values.withUnsafeBufferPointer { Data(buffer: $0) }
        return SCNGeometrySource(data: data, semantic: semantic, vectorCount: values.count,
                                 usesFloatComponents: true, componentsPerVector: components,
                                 bytesPerComponent: MemoryLayout<Float>.size, dataOffset: 0, dataStride: stride)
    }
}
