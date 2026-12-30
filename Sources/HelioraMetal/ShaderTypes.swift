import simd

// These mirror the structs in Heliora.metal. Every member is 16-byte aligned, so both sides agree.

struct FrameUniforms {
    var viewProjection = matrix_identity_float4x4
    var right = SIMD4<Float>.zero, up = SIMD4<Float>.zero, forward = SIMD4<Float>.zero
    var viewport = SIMD4<Float>.zero
    var sun = SIMD4<Float>.zero
    var options = SIMD4<Float>.zero
    var planetLight = SIMD4<Float>.zero
    var planetColor = SIMD4<Float>.zero
    var shipMatrix = matrix_identity_float4x4
    var shadowMatrix = matrix_identity_float4x4
    var shipState = SIMD4<Float>.zero
    /// Working share of each radiator panel, port then starboard. The last value of the first row is how far they are out,
    /// and the last value of the second row is the share of sunlight that reaches the ship.
    var panelsPort = SIMD4<Float>(1, 1, 1, 1), panelsStarboard = SIMD4<Float>(1, 1, 1, 1)
    /// Direction of the ship through the air and the entry heat, or -1 when the camera is among the ice of the rings.
    var flow = SIMD4<Float>.zero
    /// Colour of sunlight at the ship, and light from the sky around it.
    var shipSun = SIMD4<Float>(1, 0.965, 0.91, 0), shipSky = SIMD4<Float>.zero
    /// Eye adaptation: strength, least, most, and the share of the way taken in this frame.
    var adapt = SIMD4<Float>(0, 1, 1, 1)
    /// Direction to the middle of the world that lights the ship and the sine of its angular radius, then its colour in sunlight and the brightness of its air.
    var planetAxis = SIMD4<Float>.zero, planetAlbedo = SIMD4<Float>.zero
    /// Direction and angular radius of the brightest lit body, then the strength of its glare, the size of the stars and the light that a telescope adds.
    var glare = SIMD4<Float>.zero, sky = SIMD4<Float>(0, 1, 0, 0)
}

struct SphereInstance {
    var center = SIMD4<Float>.zero
    var axisX = SIMD4<Float>.zero, axisY = SIMD4<Float>.zero, axisZ = SIMD4<Float>.zero
    var sun = SIMD4<Float>.zero
    var colorA = SIMD4<Float>.zero, colorB = SIMD4<Float>.zero, colorC = SIMD4<Float>.zero
    var air = SIMD4<Float>.zero, haze = SIMD4<Float>.zero, airShape = SIMD4<Float>.zero
    var ring = SIMD4<Float>.zero
    /// The Sun's angular radius, body radius over Sun distance, how many bodies are in the way, and light bent through the first one's air.
    var disc = SIMD4<Float>(0.004_65, 0, 0, 0)
    var occluders = (SIMD4<Float>.zero, SIMD4<Float>.zero, SIMD4<Float>.zero, SIMD4<Float>.zero)
    /// Where this body's landforms start in the shared list, how many it has, its radius in km, and how much its poles are flattened.
    var ground = SIMD4<Float>.zero
}

struct SpriteInstance { var position: SIMD4<Float>; var color: SIMD4<Float> }
struct StarData { var direction: SIMD4<Float>, color: SIMD4<Float> }
struct DeepSkyData { var direction: SIMD4<Float>, longAxis: SIMD4<Float>, shortAxis: SIMD4<Float>, look: SIMD4<Float>, more: SIMD4<Float> }
struct SegmentInstance { var a: SIMD4<Float>, b: SIMD4<Float>, color: SIMD4<Float>, style: SIMD4<Float> }
struct RockInstance { var position: SIMD4<Float>, spin: SIMD4<Float> }
struct PlumeInstance { var origin: SIMD4<Float>, axis: SIMD4<Float>, color: SIMD4<Float>, shape: SIMD4<Float> }

struct CometInstance { var bounds: SIMD4<Float>, head: SIMD4<Float>, axis: SIMD4<Float>, bend: SIMD4<Float>, color: SIMD4<Float> }
struct AuroraInstance { var center: SIMD4<Float>, axis: SIMD4<Float>, low: SIMD4<Float>, high: SIMD4<Float>, shape: SIMD4<Float>, sun: SIMD4<Float> }
struct PlasmaTorusInstance { var center: SIMD4<Float>, axisX: SIMD4<Float>, axisY: SIMD4<Float>, axisZ: SIMD4<Float>, color: SIMD4<Float>, shape: SIMD4<Float> }

struct HullVertex {
    var x, y, z, material, nx, ny, nz, occlusion: Float
    init(_ p: SIMD3<Float>, _ n: SIMD3<Float>, material: Float, occlusion: Float) {
        x = p.x; y = p.y; z = p.z; self.material = material; nx = n.x; ny = n.y; nz = n.z; self.occlusion = occlusion
    }
}

/// Sprite shapes understood by spriteFragment.
enum SpriteShape: Float { case glow = 0, diamond, reticle, dot, target }
