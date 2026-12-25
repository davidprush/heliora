import simd

extension Landform {
    private static func s(_ shape: Shape, _ la: Double, _ lo: Double, _ radius: Double, _ height: Double, turn: Double = 0, width: Double = 0, extra: Double = 0, tint: SIMD4<Float> = .zero, seed: UInt32 = 1) -> Landform {
        Landform(shape: shape, latitude: la, longitude: lo, radius: radius, height: height, turn: turn, width: width, extra: extra, tint: tint, seed: seed)
    }
    private static let ice = SIMD4<Float>(0.96, 0.98, 1, 0.6), lava = SIMD4<Float>(0.05, 0.035, 0.03, 0.95), hydrocarbon = SIMD4<Float>(0.055, 0.035, 0.02, 1)

    /// How rough each body with ground is.
    static let styles: [BodyID: TerrainStyle] = [
        .mercury: .init(relief: 1800, rough: 22, craters: 0.74, craterOffset: 1.3 * 1.7, seed: 11),
        .venus: .init(relief: 1500, rough: 34, fade: 0.9, ridge: 0.4, calm: 0.25, wild: 1.8, seed: 12),
        .earth: .init(relief: 3000, rough: 105, fade: 0.98, ridge: 0.45, calm: 0.05, wild: 1.5, sea: 0, seed: 13),
        .mars: .init(relief: 3000, rough: 42, fade: 0.93, ridge: 0.25, calm: 0.22, wild: 1.8, craters: 0.34, craterScale: 6.5, seed: 14),
        .pluto: .init(relief: 1600, rough: 34, ridge: 0.2, craters: 0.34, craterOffset: 5, craterScale: 5.5, seed: 15),
        .ceres: .init(relief: 2200, rough: 34, craters: 0.86, craterOffset: 23.1 * 1.7, seed: 16),
        .vesta: .init(relief: 5000, rough: 42, craters: 0.92, craterOffset: 24.9 * 1.7, seed: 17),
        .moon: .init(relief: 3000, rough: 30, calm: 0.18, wild: 1.5, craters: 0.72, craterOffset: 3.1 * 1.7, seed: 18),
        .phobos: .init(relief: 700, rough: 60, craters: 0.9, craterOffset: 5.2 * 1.7, seed: 19),
        .deimos: .init(relief: 420, rough: 34, craters: 0.45, craterOffset: 7.9 * 1.7, seed: 20),
        .io: .init(relief: 700, rough: 24, ridge: 0.3, calm: 0.2, wild: 1.9, seed: 21),
        .europa: .init(relief: 160, rough: 34, fade: 0.9, ridge: 0.7, calm: 0.5, wild: 1.6, seed: 22),
        .ganymede: .init(relief: 700, rough: 30, ridge: 0.35, craters: 0.40, craterOffset: 4.6, craterScale: 6, seed: 23),
        .callisto: .init(relief: 700, rough: 26, craters: 0.92, craterOffset: 6.4 * 1.7, seed: 24),
        .mimas: .init(relief: 1500, rough: 38, craters: 0.95, craterOffset: 8.1 * 1.7, seed: 25),
        .enceladus: .init(relief: 500, rough: 34, ridge: 0.4, craters: 0.2, craterOffset: 1.9, craterScale: 5, seed: 26),
        .tethys: .init(relief: 1500, rough: 32, craters: 0.80, craterOffset: 9.3 * 1.7, seed: 27),
        .dione: .init(relief: 1100, rough: 30, craters: 0.66, craterOffset: 10.7 * 1.7, seed: 28),
        .rhea: .init(relief: 1300, rough: 32, craters: 0.85, craterOffset: 12.1 * 1.7, seed: 29),
        .titan: .init(relief: 420, rough: 24, ridge: 0.2, calm: 0.2, wild: 1.8, seed: 30),
        .iapetus: .init(relief: 2600, rough: 34, craters: 0.80, craterOffset: 13.9 * 1.7, seed: 31),
        .miranda: .init(relief: 2200, rough: 52, ridge: 0.4, craters: 0.40, craterOffset: 14.4, craterScale: 6, seed: 32),
        .ariel: .init(relief: 1300, rough: 32, ridge: 0.2, craters: 0.52, craterOffset: 15.8 * 1.7, seed: 33),
        .umbriel: .init(relief: 1500, rough: 32, craters: 0.84, craterOffset: 16.6 * 1.7, seed: 34),
        .titania: .init(relief: 1400, rough: 32, craters: 0.62, craterOffset: 17.3 * 1.7, seed: 35),
        .oberon: .init(relief: 1600, rough: 32, craters: 0.82, craterOffset: 18.2 * 1.7, seed: 36),
        .triton: .init(relief: 420, rough: 28, fade: 0.9, ridge: 0.5, craters: 0.10, craterOffset: 19.7, craterScale: 6, seed: 37),
        .charon: .init(relief: 1600, rough: 32, craters: 0.66, craterOffset: 21.4 * 1.7, seed: 38)
    ]

    /// Shapes that carry the named places. Sizes and depths follow published measurements where they exist.
    static func on(_ id: BodyID) -> [Landform] {
        switch id {
        case .mercury: [
            s(.basin, 31.65, 161.98, 800, 2200, extra: 2.5, tint: [0.62, 0.52, 0.40, 0.45], seed: 2), s(.basin, -32.89, 87.87, 360, 3000, extra: 2, seed: 3),
            s(.cliff, -54.70, 322.76, 206, 2000, turn: 48, width: 22, seed: 4), s(.crater, 57.84, 16.65, 57, 3200, extra: 0.4, tint: [0.90, 0.88, 0.86, 0.75], seed: 5)]
        case .venus: [
            s(.plain, 68, 15, 1500, 2600, seed: 2), s(.massif, 65.20, 3.30, 400, 9500, tint: [0.75, 0.70, 0.62, 0.5], seed: 3), s(.volcano, 0.50, 194.60, 198, 8000, tint: [0.16, 0.12, 0.10, 0.5], seed: 4),
            s(.crater, 12.50, 57.20, 135, 1000, seed: 5), s(.volcano, 21.90, 359.10, 138, 3000, seed: 6)]
        case .earth: [
            s(.massif, 27.988, 86.925, 26, 2650, tint: [0.93, 0.95, 0.98, 0.9], seed: 2),
            s(.canyon, 36.12, 247.95, 120, 900, turn: 12, width: 11, extra: 0.03, tint: [0.42, 0.20, 0.11, 0.65], seed: 3), s(.volcano, 19.82, 204.53, 44, 1150, tint: [0.15, 0.11, 0.09, 0.5], seed: 4)]
        case .mars: [
            s(.volcano, 18.65, 226.20, 300, 400, extra: 4, seed: 2), s(.canyon, -10.8, 287.5, 520, 2600, turn: -8, width: 42, extra: 0.05, tint: [0.33, 0.13, 0.07, 0.5], seed: 3),
            s(.canyon, -13.6, 301.5, 420, 2400, turn: -5, width: 36, extra: 0.05, tint: [0.33, 0.13, 0.07, 0.5], seed: 4), s(.massif, -5.08, 137.85, 44, 900, seed: 5)]
        case .pluto: [
            s(.cells, 19.51, 178.69, 520, -2600, extra: 14, tint: [0.96, 0.91, 0.82, 0.8], seed: 2), s(.massif, -15.61, 177.38, 142, 5400, tint: [0.80, 0.76, 0.72, 0.6], seed: 3),
            s(.massif, 3.26, 169.58, 120, 3600, tint: [0.78, 0.72, 0.66, 0.5], seed: 4), s(.volcano, -21.36, 173.24, 82, 4000, seed: 5)]
        case .ceres: [
            s(.crater, 19.82, 239.34, 46, 3600, seed: 2), s(.spot, 19.86, 239.7, 7, 0, tint: [1.0, 0.99, 0.95, 1], seed: 3), s(.spot, 20.2, 241.6, 9, 0, tint: [0.95, 0.94, 0.90, 0.8], seed: 4),
            s(.massif, -10.48, 316.20, 11, 4800, tint: [0.34, 0.33, 0.32, 0.6], seed: 5), s(.basin, -10.77, 123.99, 140, 4000, extra: 1, seed: 6)]
        case .vesta: [
            s(.crater, -71.95, 86.30, 226, 13000, extra: 1.45, seed: 2), s(.crater, 8.98, 339.55, 34, 6500, tint: [0.22, 0.20, 0.18, 0.4], seed: 3), s(.crater, 13.5, 343.5, 27, 5000, seed: 4), s(.canyon, -9.05, 196.23, 270, 3500, width: 9, extra: 0.1, seed: 5)]
        case .moon: [
            s(.massif, -43.30, 348.78, 9, 1500, tint: [0.75, 0.74, 0.72, 0.5], seed: 2), s(.massif, 9.62, 339.92, 8, 900, tint: [0.7, 0.69, 0.67, 0.4], seed: 3), s(.crater, -89.67, 129.78, 10.5, 3900, seed: 4)]
        case .phobos: [s(.crater, 1, 311, 4.5, 1600, tint: [0.36, 0.33, 0.31, 0.6], seed: 2), s(.crater, -80, 150, 2.7, 700, seed: 3), s(.crater, -11, 306, 1, 260, seed: 4)]
        case .deimos: [s(.crater, 12.5, 1.8, 0.5, 130, seed: 2), s(.crater, 22, 356.5, 0.95, 220, seed: 3), s(.basin, -80, 90, 4.5, 700, extra: 0.6, seed: 4)]
        case .io: [
            s(.patera, 13.01, 51.21, 113, 1200, extra: 1, tint: lava, seed: 2), s(.patera, -18.71, 104.72, 15, 900, extra: 1.4, tint: lava, seed: 3), s(.spot, -18.71, 104.72, 640, 0, extra: 0.84, tint: [0.62, 0.16, 0.05, 0.85], seed: 4),
            s(.patera, 62.76, 236.47, 60, 1100, extra: 1.3, tint: lava, seed: 5), s(.patera, 60.9, 240.8, 34, 900, extra: 1, tint: lava, seed: 6), s(.massif, -3.75, 90.89, 230, 16500, tint: [0.78, 0.70, 0.48, 0.4], seed: 7),
            s(.patera, -1.52, 206.06, 14, 700, extra: 1, tint: lava, seed: 8), s(.spot, -1.52, 206.06, 170, 0, extra: 0.8, tint: [0.96, 0.95, 0.86, 0.7], seed: 9)]
        case .europa: [
            s(.chaos, 9.70, 87.30, 72, 260, extra: 9, tint: [0.45, 0.24, 0.13, 0.55], seed: 2), s(.crater, -25.20, 88.60, 22.5, 550, extra: 0.8, tint: [0.98, 0.98, 1, 0.8], seed: 3), s(.ridge, -43.80, 146.50, 600, 260, turn: -8, width: 9, tint: [0.95, 0.94, 0.92, 0.8], seed: 4),
            s(.chaos, -46.70, 178.80, 48, 300, extra: 7, tint: [0.40, 0.20, 0.10, 0.6], seed: 5), s(.ridge, 12, 82, 700, 220, turn: 62, width: 7, tint: [0.42, 0.18, 0.08, 0.8], seed: 6), s(.ridge, 4, 92, 760, 220, turn: -48, width: 6, tint: [0.42, 0.18, 0.08, 0.8], seed: 7),
            s(.spot, -25.20, 88.60, 420, 0, tint: [1, 1, 1, 0.35], seed: 8)]
        case .ganymede: [s(.crater, -38, 193.69, 53, 1500, extra: 0.2, tint: ice, seed: 2), s(.spot, -38, 193.69, 700, 0, tint: [0.94, 0.95, 0.97, 0.6], seed: 3), s(.crater, 11.14, 332.74, 47, 1300, extra: 0.2, tint: ice, seed: 4), s(.spot, 45, 233, 1500, 0, tint: [0.22, 0.19, 0.16, 0.55], seed: 5)]
        case .callisto: [
            s(.basin, 14.70, 304, 1500, 900, extra: 11, seed: 2), s(.spot, 14.70, 304, 330, 0, tint: [0.62, 0.57, 0.50, 0.6], seed: 3), s(.basin, 32.20, 220.10, 700, 800, extra: 8, seed: 4), s(.spot, 32.20, 220.10, 130, 0, tint: [0.62, 0.57, 0.50, 0.6], seed: 5)]
        case .mimas: [s(.crater, -1.38, 248.24, 69.5, 10000, extra: 0.65, seed: 2), s(.crater, -35.40, 163.96, 32, 5000, extra: 0.3, seed: 3)]
        case .enceladus: [
            s(.canyon, -86.91, 129.46, 88, 500, turn: 35, width: 2.6, extra: 0.25, tint: [0.36, 0.66, 0.80, 0.9], seed: 2), s(.canyon, -80.59, 74.13, 64, 500, turn: -20, width: 2.4, extra: 0.25, tint: [0.36, 0.66, 0.80, 0.9], seed: 3),
            s(.canyon, -81.62, 205.52, 82, 500, turn: -68, width: 2.4, extra: 0.25, tint: [0.36, 0.66, 0.80, 0.9], seed: 4), s(.canyon, -75.63, 222.44, 56, 450, turn: -86, width: 2.2, extra: 0.25, tint: [0.36, 0.66, 0.80, 0.9], seed: 5)]
        case .tethys: [s(.crater, 32.82, 231.11, 200, 7500, extra: 0.3, seed: 2), s(.canyon, -14, 353.90, 430, 3000, turn: 78, width: 48, extra: 0.1, seed: 3), s(.crater, -10.83, 110.78, 75, 3500, extra: 0.3, seed: 4)]
        case .dione: [
            s(.canyon, 17.70, 112.83, 400, 1500, turn: 70, width: 9, extra: 0.1, tint: ice, seed: 2), s(.canyon, 4.94, 58.65, 400, 1500, turn: 80, width: 9, extra: 0.1, tint: ice, seed: 3), s(.canyon, -20, 85, 420, 1500, turn: 50, width: 10, extra: 0.1, tint: ice, seed: 4),
            s(.canyon, 12, 84, 380, 1300, turn: -62, width: 8, extra: 0.1, tint: ice, seed: 5), s(.canyon, -48, 44, 380, 1300, turn: 35, width: 9, extra: 0.1, tint: ice, seed: 6), s(.crater, -57, 215, 175, 5000, extra: 0.3, seed: 7)]
        case .rhea: [s(.crater, -14.10, 247.90, 23.5, 4200, extra: 0.3, tint: ice, seed: 2), s(.spot, -14.10, 247.90, 300, 0, tint: [1, 1, 1, 0.55], seed: 3), s(.crater, 34.20, 208.30, 180, 5000, extra: 0.4, seed: 4), s(.canyon, 25, 81, 290, 2200, turn: 78, width: 14, extra: 0.1, tint: ice, seed: 5)]
        case .titan: [
            s(.sea, 68, 50, 520, -900, tint: hydrocarbon, seed: 2), s(.sea, 79.70, 112.10, 250, -900, tint: hydrocarbon, seed: 3), s(.sea, 85.10, 20.30, 190, -900, tint: hydrocarbon, seed: 4), s(.sea, -72, 177, 100, -700, tint: hydrocarbon, seed: 5),
            s(.plain, -10, 195, 900, -350, tint: [0.16, 0.085, 0.04, 0.75], seed: 6), s(.spot, -15, 260, 1300, 0, tint: [0.72, 0.56, 0.36, 0.6], seed: 7), s(.massif, -14.65, 319.58, 32, 1500, seed: 8), s(.crater, 20.10, 272.80, 196, 900, extra: 0.2, seed: 9)]
        case .iapetus: [
            s(.ridge, 0, 224, 560, 15000, width: 14, seed: 2), s(.ridge, 0, 143.3, 380, 11000, width: 13, seed: 3), s(.ridge, 0, 295.3, 330, 9000, width: 14, seed: 4), s(.basin, 16.90, 331.60, 290, 7000, extra: 1.5, seed: 5), s(.basin, -40.50, 95.30, 252, 7000, extra: 1.5, seed: 6)]
        case .miranda: [
            s(.cliff, -18.30, 347.80, 70, 9500, turn: 62, width: 9, extra: 1.0, tint: [0.80, 0.81, 0.83, 0.35], seed: 2), s(.basin, -66.90, 325.70, 105, 1100, extra: 5, tint: [0.76, 0.77, 0.78, 0.5], seed: 3), s(.basin, -29.10, 73.70, 150, 1400, extra: 8, seed: 4), s(.basin, -24.80, 257.10, 150, 1400, extra: 7, seed: 5)]
        case .ariel: [s(.canyon, -33.70, 246, 300, 4000, turn: 20, width: 26, extra: 0.1, seed: 2), s(.canyon, -27.60, 347.50, 180, 3500, turn: 55, width: 20, extra: 0.1, seed: 3), s(.crater, -71.50, 339.70, 35.5, 2800, extra: 0.25, seed: 4), s(.canyon, -14.90, 340, 150, 2500, turn: -10, width: 14, seed: 5)]
        case .umbriel: [s(.crater, -7.90, 273.60, 65.5, 4000, extra: 0.3, seed: 2), s(.spot, -7.90, 273.60, 36, 0, extra: 0.7, tint: [0.80, 0.80, 0.82, 0.9], seed: 3), s(.crater, -4.70, 311.60, 49, 3500, extra: 0.4, seed: 4)]
        case .titania: [s(.canyon, -33.30, 335, 600, 4200, turn: 50, width: 40, extra: 0.1, tint: [0.70, 0.64, 0.60, 0.4], seed: 2), s(.crater, -15.80, 287.10, 163, 4500, extra: 0.4, seed: 3), s(.crater, -12.40, 45.20, 67, 3500, extra: 0.3, seed: 4), s(.canyon, -14.70, 26.50, 200, 3000, turn: 60, width: 20, seed: 5)]
        case .oberon: [s(.crater, -46.10, 44.40, 103, 5000, extra: 0.5, seed: 2), s(.spot, -46.10, 44.40, 52, 0, tint: [0.10, 0.085, 0.08, 0.8], seed: 3), s(.canyon, -16.30, 323.50, 265, 3800, turn: 40, width: 28, extra: 0.1, seed: 4), s(.massif, -38, 300, 45, 10500, seed: 5)]
        case .triton: [
            s(.chaos, 18, 335, 450, -420, extra: 13, seed: 2), s(.spot, -57, 35, 26, 0, tint: [0.18, 0.15, 0.14, 0.75], seed: 3), s(.spot, -50.5, 359.5, 24, 0, tint: [0.18, 0.15, 0.14, 0.75], seed: 4), s(.spot, -55, 15, 20, 0, tint: [0.20, 0.17, 0.15, 0.6], seed: 5), s(.volcano, -57, 35, 6, 180, seed: 6),
            s(.plain, 28, 24, 90, -250, seed: 7), s(.patera, 17, 28.5, 40, 500, tint: [0.80, 0.72, 0.68, 0.4], seed: 8)]
        case .charon: [
            s(.spot, 82, 350, 260, 0, tint: [0.40, 0.17, 0.10, 0.8], seed: 2), s(.canyon, 24, 10, 350, 6500, turn: 8, width: 28, extra: 0.1, seed: 3), s(.canyon, 4.80, 294.40, 190, 6000, turn: 25, width: 18, extra: 0.1, seed: 4),
            s(.plain, -18, 10, 420, -700, seed: 5), s(.massif, 3.60, 30.80, 17, 4000, seed: 6), s(.crater, 58.53, 40.58, 130, 6000, extra: 0.2, seed: 7)]
        default: []
        }
    }
}
