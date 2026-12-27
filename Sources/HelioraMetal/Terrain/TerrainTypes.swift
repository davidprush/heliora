import HelioraCore
import simd

// These mirror the structs in TerrainField.metal and Terrain.metal.

struct TerrainOctaveData { var cell = SIMD4<Int32>.zero, place = SIMD4<Float>.zero, more = SIMD4<Float>.zero }

struct LandformData {
    var direction: SIMD4<Float>, axis: SIMD4<Float>, shape: SIMD4<Float>, tint: SIMD4<Float>
    init(_ l: Landform, radius: Double) {
        direction = SIMD4(l.direction.float, Float(l.radius / radius)); axis = SIMD4(l.axis.float, Float(max(l.width / l.radius, 1e-3)))
        shape = SIMD4(l.shape.rawValue, Float(l.height), Float(l.extra), Float(l.seed)); tint = l.tint
    }
}

/// Landforms of all bodies in one list, for the view from orbit.
struct LandformList {
    static let shared = LandformList()
    var values: [LandformData] = [], ranges: [BodyID: Range<Int>] = [:]
    init() {
        for b in Catalog.bodies { if let f = HeightField.of(b.id), !f.landforms.isEmpty { let i = values.count; values += f.landforms.map { LandformData($0, radius: b.radius) }; ranges[b.id] = i..<values.count } }
    }
}

struct TerrainTileData {
    var out = SIMD4<Float>.zero, across = SIMD4<Float>.zero, upward = SIMD4<Float>.zero, centre = SIMD4<Float>.zero, longitude = SIMD4<Float>.zero, mapPlace = SIMD4<Float>.zero
    var mapCell = SIMD4<Int32>.zero
    var scale = SIMD4<Float>.zero, style = SIMD4<Float>.zero, more = SIMD4<Float>.zero
    var counts = SIMD4<UInt32>.zero
    static let octaves = 42, landforms = 16
    static let stride = 11 * 16 + octaves * 48 + landforms * 16

    /// Writes a tile the way the shader reads it. Everything that needs double precision happens here.
    static func write(_ tile: CubeTile, field: HeightField, slot: Int, centreHeight: Double, to raw: UnsafeMutableRawPointer) {
        let f = CubeTile.axes[tile.face], c = tile.tangents, p0 = f.out + c.x * f.u + c.y * f.v, length = p0.length, d = p0 / length, r = field.body.radius
        var t = TerrainTileData()
        t.out = SIMD4(f.out.float, Float(c.x)); t.across = SIMD4(f.u.float, Float(c.y)); t.upward = SIMD4(f.v.float, Float(length)); t.centre = SIMD4(d.float, Float(tile.half))
        let axisDistance = sqrt(d.x * d.x + d.y * d.y), onPole = axisDistance < 1e-7
        t.longitude = SIMD4(onPole ? 1 : Float(d.x / axisDistance), onPole ? 0 : Float(d.y / axisDistance), onPole ? 0 : Float(axisDistance), Float(d.z))
        if let m = field.relief {
            let x = ((onPole ? 0 : atan2(d.y, d.x)) / (2 * .pi) + 0.5) * Double(m.width) - 0.5, y = acos(d.z.clamped(-1, 1)) / .pi * Double(m.height) - 0.5
            t.mapPlace = SIMD4(Float(x - x.rounded(.down)), Float(y - y.rounded(.down)), Float(Double(m.width) / (2 * .pi)), Float(Double(m.height) / .pi))
            t.mapCell = SIMD4(Int32(x.rounded(.down)), Int32(y.rounded(.down)), Int32(m.width), Int32(m.height))
            t.more.y = Float(.pi * r / Double(m.height)); t.more.z = 1
        }
        let s = field.style
        t.scale = SIMD4(Float(r), Float(centreHeight), Float(HeightField.texel(level: tile.level)), Float(HeightField.texel(level: max(0, tile.level - 1))))
        t.style = SIMD4(Float(s.calm), Float(s.wild), Float(s.ridge), Float(s.sea ?? 0)); t.more.x = Float(field.complexRadius); t.more.w = s.sea == nil ? 0 : 1
        // Only the landforms that reach this tile are passed on.
        let reach = tile.size * 0.75
        var near: [SIMD4<Float>] = []
        for (i, l) in field.landforms.enumerated() {
            let e = d - l.direction
            if e.length < 2 * l.radius / r + reach, near.count < landforms { near.append(SIMD4(e.float, Float(i))) }
        }
        t.counts = SIMD4(UInt32(field.octaves.count), UInt32(field.craters.count), UInt32(near.count), UInt32(slot))
        raw.storeBytes(of: t, as: TerrainTileData.self)
        let waves = raw.advanced(by: 11 * 16).assumingMemoryBound(to: TerrainOctaveData.self)
        func split(_ p: Vec3, _ frequency: Double, seed: UInt32, more: SIMD4<Float>) -> TerrainOctaveData {
            let c = p.rounded(.down)
            return TerrainOctaveData(cell: SIMD4(Int32(c.x), Int32(c.y), Int32(c.z), Int32(bitPattern: seed)), place: SIMD4((p - c).float, Float(frequency)), more: more)
        }
        for (i, o) in field.octaves.enumerated() { waves[i] = split(d * o.frequency, o.frequency, seed: o.seed, more: SIMD4(Float(o.height), 0, 0, 0)) }
        for (i, o) in field.craters.enumerated() { waves[26 + i] = split(d * o.frequency + o.offset, o.frequency, seed: o.seed, more: SIMD4(Float(o.density), Float(o.weight), o.orbital ? 1 : 0, 0)) }
        let forms = raw.advanced(by: 11 * 16 + octaves * 48).assumingMemoryBound(to: SIMD4<Float>.self)
        for (i, l) in near.enumerated() { forms[i] = l }
    }
}

struct TerrainFrameData {
    var viewProjection = matrix_identity_float4x4
    var bodyX = SIMD4<Float>.zero, bodyY = SIMD4<Float>.zero, bodyZ = SIMD4<Float>.zero
    var sun = SIMD4<Float>.zero, camera = SIMD4<Float>.zero, fade = SIMD4<Float>.zero
    var sunColor = SIMD4<Float>.zero, sky = SIMD4<Float>.zero, rock = SIMD4<Float>.zero, dust = SIMD4<Float>.zero
    var shadows = (matrix_identity_float4x4, matrix_identity_float4x4, matrix_identity_float4x4, matrix_identity_float4x4)
    var shipShadow = matrix_identity_float4x4
    var reach = SIMD4<Float>.zero, place = SIMD4<Float>.zero
}

/// Shadow maps that grow with distance from the camera. Each covers a square of the ground as the Sun sees it.
struct ShadowCascades {
    static let count = 4
    /// Half widths in km. All maps grow with the height of the camera.
    static func widths(clearance: Double, radius: Double) -> [Double] {
        let c = max(clearance, 0.02)
        return [max(0.07, c * 1.0), max(0.55, c * 3.4), max(4.8, c * 12), max(40, c * 55)].map { min($0, radius * 0.5) }
    }
    /// The three wide maps take turns, so a frame draws at most two. Stills draw all of them.
    static func isDue(_ layer: Int, frame: Int) -> Bool { layer == 0 || (layer == 1 ? frame % 2 == 0 : frame % 4 == (layer == 2 ? 1 : 3)) }

    /// From body axes around the camera to the map. The map moves in whole texels, so the edges of shadows hold still.
    static func matrix(half: Double, camera: Vec3, ahead: Vec3, sun s: Vec3, side: Int) -> simd_float4x4 {
        let a = s.anyPerpendicular, b = s.cross(a), texel = 2 * half / Double(side), focus = camera + ahead * half * 0.62
        func snapped(_ v: Double) -> Double { (v / texel).rounded(.down) * texel }
        let c = a * snapped(focus.dot(a)) + b * snapped(focus.dot(b)) + s * focus.dot(s) - camera, deep = half * 6 + 12, k = 1 / half
        return simd_double4x4(columns: (SIMD4(a.x * k, b.x * k, -s.x / (2 * deep), 0), SIMD4(a.y * k, b.y * k, -s.y / (2 * deep), 0), SIMD4(a.z * k, b.z * k, -s.z / (2 * deep), 0),
                                        SIMD4(-c.dot(a) * k, -c.dot(b) * k, 0.5 + c.dot(s) / (2 * deep), 1))).float
    }
}

/// The same maps for the hull, from places in the world around the camera. It mirrors LandShade in Ship.metal.
struct LandShadeData {
    var maps = (matrix_identity_float4x4, matrix_identity_float4x4, matrix_identity_float4x4, matrix_identity_float4x4), reach = SIMD4<Float>.zero
    init() {}
    init(_ f: TerrainFrameData) {
        func row(_ v: SIMD4<Float>) -> SIMD4<Float> { SIMD4(v.x, v.y, v.z, 0) }
        let turn = simd_float4x4(columns: (row(f.bodyX), row(f.bodyY), row(f.bodyZ), SIMD4(0, 0, 0, 1))).transpose
        maps = (f.shadows.0 * turn, f.shadows.1 * turn, f.shadows.2 * turn, f.shadows.3 * turn); reach = f.sun.w > 0 ? f.reach : .zero
    }
}

struct TileDrawData { var center: SIMD4<Float>, up: SIMD4<Float>, morph: SIMD4<Float>, detail: SIMD4<Float> }
struct GroundRockData { var position: SIMD4<Float>, spin: SIMD4<Float>, color: SIMD4<Float> }

/// The camera close to a body, in the body's own axes and in double precision. Everything on the ground is placed from here, so a
/// parked ship and the stones around it never shake.
public struct RenderAnchor: Sendable {
    public var body: BodyID
    /// Camera from the body's centre in body-fixed axes, km.
    public var camera: Vec3
    /// Body-fixed axes to the ecliptic.
    public var orientation: simd_quatd
    /// Height of the camera over the ground, km.
    public var clearance: Double
    /// 0 far out and 1 where the ground is drawn alone.
    public var opacity: Double
}

/// The ground part of a scene.
struct TerrainScene {
    var anchor: RenderAnchor
    var sphere: SphereInstance
    /// Direction to the Sun in body axes and the share of sunlight there.
    var sun: Vec3, sunlight: Double
    /// Camera-relative ship position in body axes, km, when the ship is close to the ground.
    var ship: Vec3?
    /// Finish every tile before drawing. Used for still pictures.
    var isComplete = false
    var rocks = true
}
