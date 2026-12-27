import Foundation
import simd

/// Shares a wanted push and turn among the cold-gas ports, so the puffs in the picture are those that really fly the ship.
enum ReactionControl {
    /// Arm in metres that makes a turn weigh as much as a push.
    static let arm: Float = 22
    static let ports = MeridianMesh.thrusters
    /// What each port does at full thrust: a push against its jet, and the turn that push gives around the middle of the ship.
    static let effects: [(push: SIMD3<Float>, turn: SIMD3<Float>)] = ports.map { (-$0.direction, simd_cross($0.position, -$0.direction) / arm) }

    /// Opening of each port from 0 to 1 for a push and a turn in ship axes, each up to 1 a side. Ports only push, so the least opening that fits is found under that rule.
    static func openings(push: SIMD3<Float>, turn: SIMD3<Float>, working: (Int) -> Float = { _ in 1 }) -> [Float] {
        guard simd_length(push) > 0.004 || simd_length(turn) > 0.004 else { return [Float](repeating: 0, count: ports.count) }
        let limit = ports.indices.map { max(0, min(1, working($0))) }, thrift: Float = 0.02
        var open = [Float](repeating: 0, count: ports.count), left = push, twist = turn
        for _ in 0..<60 {
            for i in ports.indices where limit[i] > 0 {
                let e = effects[i], size = simd_length_squared(e.push) + simd_length_squared(e.turn) + thrift
                let better = min(limit[i], max(0, open[i] + (simd_dot(e.push, left) + simd_dot(e.turn, twist) - thrift * open[i]) / size)), change = better - open[i]
                open[i] = better; left -= e.push * change; twist -= e.turn * change
            }
        }
        return open.map { $0 < 0.03 ? 0 : $0 }
    }
    /// Push and turn that a set of openings gives.
    static func result(_ open: [Float]) -> (push: SIMD3<Float>, turn: SIMD3<Float>) {
        zip(open, effects).reduce((.zero, .zero)) { ($0.0 + $1.1.push * $1.0, $0.1 + $1.1.turn * $1.0) }
    }
}
