import CoreGraphics
import Foundation

/// Arc Search's easter egg: the logo on the empty home screen spins like a fidget spinner when
/// flicked, slows down by itself and settles upright with a small bounce. Pulled by its centre it comes off its place
/// (`Pull`), whatever its spin is doing.
public enum MobileFidget {
    /// The spin loses speed with this time constant, in seconds. Arc Search's, measured frame by frame in 60fps.design's
    /// clip: in both flicks the angle left to upright shrinks at 2.0 a second.
    public static let friction: Double = 0.5
    /// A finger slower than this (radians a second) lets go of the logo without spinning it.
    public static let restSpeed: Double = 1.2
    /// The spin comes upright at this speed, which carries it about 3 degrees past: the small bounce.
    public static let arrivalSpeed: Double = 1
    /// A flick spins no faster than this.
    public static let maximumSpeed: Double = 60

    /// The angle and speed one frame later. The finger lifts after the frame on screen began, so the first step's time
    /// can be negative: the logo waits for the next one instead of turning back.
    public static func step(angle: Double, speed: Double, friction: Double = friction, elapsed: Double) -> (angle: Double, speed: Double) {
        let slowed = speed * exp(-max(0, elapsed) / friction)
        return (angle + (speed - slowed) * friction, slowed)
    }

    public static func isSpinning(speed: Double) -> Bool {
        abs(speed) >= restSpeed
    }

    /// The upright angle the logo settles on: the whole turn it is heading for, or the nearest when it isn't moving.
    public static func restAngle(from angle: Double, speed: Double) -> Double {
        let turn = 2 * Double.pi
        return (angle / turn).rounded(speed == 0 ? .toNearestOrAwayFromZero : speed > 0 ? .up : .down) * turn
    }

    /// The angle and speed one frame later while it settles: a spring (stiffness 120, damping 9) pulls it to `rest`. Solved
    /// exactly, so it moves the same at any frame rate.
    public static func settle(angle: Double, speed: Double, rest: Double, elapsed: Double) -> (angle: Double, speed: Double) {
        let stiffness = 120.0, decay = 9.0 / 2, frequency = (stiffness - decay * decay).squareRoot()
        let elapsed = max(0, elapsed), distance = angle - rest
        let fade = exp(-decay * elapsed), cosine = cos(frequency * elapsed), sine = sin(frequency * elapsed) / frequency
        return (rest + fade * (distance * cosine + (speed + decay * distance) * sine),
                fade * (speed * cosine - (decay * speed + stiffness * distance) * sine))
    }

    /// The logo from the moment it is let go until it is upright and still. Where it comes to rest is settled at the
    /// start, so a flick only ever slows down on its way there (#3015).
    public struct Spin: Sendable {
        public private(set) var angle: Double
        public private(set) var speed: Double
        /// The upright angle it is heading for.
        public let rest: Double
        /// While it spins: its own time constant, which brings it to `rest` at `arrivalSpeed`. Nil once it settles.
        private var friction: Double?

        /// `speed` is a `launchSpeed`: 0 settles at the nearest upright angle. A flick goes on to the first one it can
        /// reach without slowing down more sharply than `MobileFidget.friction`, or speeding up.
        public init(angle: Double, speed: Double) {
            (self.angle, self.speed) = (angle, speed)
            let excess = speed == 0 ? 0 : speed - (speed > 0 ? arrivalSpeed : -arrivalSpeed)
            rest = restAngle(from: angle + excess * MobileFidget.friction, speed: speed)
            friction = speed == 0 ? nil : (rest - angle) / excess
        }

        public var isSettling: Bool { friction == nil }
        public var isSettled: Bool { isSettling && MobileFidget.isSettled(angle: angle, speed: speed, rest: rest) }

        /// One frame later.
        public mutating func advance(elapsed: Double) {
            guard let friction else {
                return (angle, speed) = MobileFidget.settle(angle: angle, speed: speed, rest: rest, elapsed: elapsed)
            }
            (angle, speed) = MobileFidget.step(angle: angle, speed: speed, friction: friction, elapsed: elapsed)
            if (rest - angle) * speed <= 0 { self.friction = nil }
        }
    }

    /// Too close to `rest` and too slow for anyone to see it move.
    public static func isSettled(angle: Double, speed: Double, rest: Double) -> Bool {
        abs(angle - rest) < 0.001 && abs(speed) < 0.01
    }

    /// The finger's angle round the centre, or nil within 15 pt of it, where a small move is a big turn: a slow drag
    /// across the centre flung the logo round.
    public static func fingerAngle(x: Double, y: Double) -> Double? {
        hypot(x, y) < 15 ? nil : atan2(y, x)
    }

    /// The speed a flick starts with, from how fast the finger went round the centre; none for a slow drag.
    public static func launchSpeed(angularVelocity: Double) -> Double {
        isSpinning(speed: angularVelocity) ? min(maximumSpeed, max(-maximumSpeed, angularVelocity)) : 0
    }

    /// How many quarter turns lie between two angles: one tick of the haptics for each.
    public static func quarterTurns(from: Double, to: Double) -> Int {
        abs(Int((to / (.pi / 2)).rounded(.down)) - Int((from / (.pi / 2)).rounded(.down)))
    }

    /// Whether a finger that lands this far from the logo's centre pulls it off its place; further out it turns it. In
    /// 60fps.design's clip the logo grows before it moves when it is pulled and not at all when it is flicked, so neither
    /// the finger's speed nor its direction decides. The clip shows no finger: 33 pt, half the way to the logo's edge,
    /// is Cra's choice.
    public static func pulls(x: Double, y: Double) -> Bool {
        hypot(x, y) < 33
    }

    /// How much larger the logo is while it is held, and the spring it grows and shrinks on. Measured in the clip.
    public static let heldScale: Double = 1.2
    static let growth = MobileMotion.Spring(response: 0.2, dampingRatio: 1)
    /// Brings the logo back to its place. Fitted to both pulls in the clip, to within 1 pt.
    static let homing = MobileMotion.Spring(response: 0.5, dampingRatio: 0.52)

    /// The logo off its place: under the finger, then on its way back. The spin goes on by itself meanwhile, as in the
    /// clip, where a logo picked up 18° before upright kept slowing down at the same rate.
    public struct Pull: Equatable, Sendable {
        /// From its place, in points.
        public private(set) var offset = CGVector.zero
        public private(set) var scale = 1.0
        public private(set) var isHeld = false
        private var velocity = CGVector.zero
        private var scaleSpeed = 0.0
        /// Where it was as the finger landed, and when the finger last moved.
        private var caught = CGVector.zero
        private var movedAt = 0.0

        public init() {}

        /// A finger lands on it, at rest or on its way back.
        public mutating func hold(at time: Double) {
            (isHeld, caught, velocity, movedAt) = (true, offset, .zero, time)
        }

        /// The finger is this far from where it landed.
        public mutating func drag(x: Double, y: Double, at time: Double) {
            // Touches come once a screen refresh: any closer, one was handled late and would throw the logo too far.
            let elapsed = max(1.0 / 120, time - movedAt), next = CGVector(dx: caught.dx + x, dy: caught.dy + y)
            velocity.dx = velocity.dx * 0.5 + (next.dx - offset.dx) / elapsed * 0.5
            velocity.dy = velocity.dy * 0.5 + (next.dy - offset.dy) / elapsed * 0.5
            (offset, movedAt) = (next, time)
        }

        /// It keeps the finger's speed, as in the clip, unless the finger had stopped.
        public mutating func release(at time: Double) {
            isHeld = false
            if time - movedAt >= 0.1 { velocity = .zero }
        }

        /// One frame later.
        public mutating func advance(elapsed: Double) {
            let size = isHeld ? heldScale : 1
            let grown = growth.step(offset: scale - size, velocity: scaleSpeed, after: elapsed)
            (scale, scaleSpeed) = (size + grown.offset, grown.velocity)
            if abs(grown.offset) < 0.001, abs(scaleSpeed) < 0.01 { (scale, scaleSpeed) = (size, 0) }
            guard !isHeld else { return }
            let x = homing.step(offset: offset.dx, velocity: velocity.dx, after: elapsed)
            let y = homing.step(offset: offset.dy, velocity: velocity.dy, after: elapsed)
            (offset, velocity) = (CGVector(dx: x.offset, dy: y.offset), CGVector(dx: x.velocity, dy: y.velocity))
            if hypot(offset.dx, offset.dy) < 0.1, hypot(velocity.dx, velocity.dy) < 2 { (offset, velocity) = (.zero, .zero) }
        }

        /// Nothing to draw until the finger moves: held and grown, or back in its place.
        public var isStill: Bool {
            isHeld ? scale == heldScale : scale == 1 && offset == .zero
        }
    }
}
