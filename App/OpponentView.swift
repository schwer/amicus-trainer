import AmicusKit
import SwiftUI

/// One opponent stroke scheduled at a moment in time (synced to a robot launch).
///
/// The renderer only needs the stroke and its contact time, so a recorded video clip can later
/// replace the drawing: play the clip so that its contact frame lands on `contactTime`.
struct OpponentCue: Identifiable, Equatable {
    let id: Int
    let ballNumber: Int
    let stroke: OpponentStroke
    /// Seconds since the reference date (`Date.timeIntervalSinceReferenceDate`).
    var contactTime: Double
}

/// The table and an animated opponent as seen from the player's end.
/// Meant to be watched from about 3 m away, on a phone mounted behind and above the robot.
struct OpponentView: View {
    let cues: [OpponentCue]

    var body: some View {
        TimelineView(.animation) { context in
            Canvas { gc, size in
                let now = context.date.timeIntervalSinceReferenceDate
                OpponentRenderer(size: size).draw(in: &gc, cues: cues, now: now)
            }
        }
        .background(Color(red: 0.08, green: 0.09, blue: 0.12))
    }
}

/// Pinhole camera at the player's end, tilted down at the table.
/// Portrait screens use a higher, steeper view so the table fills more of the tall screen.
/// The framing is fitted so the whole table and the opponent are always visible.
struct Projector {
    let eyeY: Double
    let eyeZ: Double
    let cosPitch: Double
    let sinPitch: Double
    let f: CGFloat
    let originX: CGFloat
    let originY: CGFloat

    init(size: CGSize) {
        let portrait = size.height > size.width
        eyeY = portrait ? 1.15 : 0.6
        eyeZ = portrait ? -0.7 : -0.9
        let pitch = (portrait ? 24.0 : 6.0) * .pi / 180
        cosPitch = cos(pitch)
        sinPitch = sin(pitch)

        // Fit these points (table corners, opponent's head and reach) into the view.
        let w = Table.halfWidth
        let keys = [Vec3(-w, 0, 0), Vec3(w, 0, 0), Vec3(-w, 0, Table.length), Vec3(w, 0, Table.length),
                    Vec3(0, 1.0, 3.45), Vec3(-0.7, 0.9, 3.4), Vec3(0.7, 0.9, 3.4)]
        var minX = Double.infinity, maxX = -Double.infinity, minY = Double.infinity, maxY = -Double.infinity
        let eyeY = self.eyeY, eyeZ = self.eyeZ, cp = cosPitch, sp = sinPitch
        for k in keys {
            let n = Self.normalized(k, eyeY: eyeY, eyeZ: eyeZ, cosPitch: cp, sinPitch: sp)
            minX = min(minX, n.x); maxX = max(maxX, n.x)
            minY = min(minY, n.y); maxY = max(maxY, n.y)
        }
        f = min(size.width * 0.96 / CGFloat(maxX - minX), size.height * 0.88 / CGFloat(maxY - minY))
        originX = size.width / 2 - f * CGFloat(minX + maxX) / 2
        originY = size.height * 0.52 + f * CGFloat(minY + maxY) / 2
    }

    /// Camera-space coordinates divided by depth.
    private static func normalized(_ v: Vec3, eyeY: Double, eyeZ: Double,
                                   cosPitch: Double, sinPitch: Double) -> (x: Double, y: Double, depth: Double) {
        let vy = v.y - eyeY, vz = v.z - eyeZ
        let depth = max(-vy * sinPitch + vz * cosPitch, 0.05)
        let up = vy * cosPitch + vz * sinPitch
        return (v.x / depth, up / depth, depth)
    }

    func point(_ v: Vec3) -> CGPoint {
        let n = Self.normalized(v, eyeY: eyeY, eyeZ: eyeZ, cosPitch: cosPitch, sinPitch: sinPitch)
        return CGPoint(x: originX + f * CGFloat(n.x), y: originY - f * CGFloat(n.y))
    }

    /// Pixels per metre at depth z (on the table's centre line).
    func scale(atZ z: Double) -> CGFloat {
        f / CGFloat(Self.normalized(Vec3(0, 0, z), eyeY: eyeY, eyeZ: eyeZ, cosPitch: cosPitch, sinPitch: sinPitch).depth)
    }
}

struct OpponentRenderer {
    let size: CGSize
    let camera: Projector

    init(size: CGSize) {
        self.size = size
        camera = Projector(size: size)
    }

    private static let opponentZ = 3.45
    private static let floorY = -0.76

    func draw(in gc: inout GraphicsContext, cues: [OpponentCue], now: Double) {
        drawFloor(&gc)

        // The opponent follows the cue whose swing is under way (or the next one coming up).
        let active = cues
            .filter { now - $0.contactTime < $0.stroke.animationEnd }
            .min { a, b in
                let aStarted = now >= a.contactTime - OpponentStroke.leadTime
                let bStarted = now >= b.contactTime - OpponentStroke.leadTime
                if aStarted != bStarted { return aStarted }
                // Prefer the newer stroke once both have started.
                return aStarted ? a.contactTime > b.contactTime : a.contactTime < b.contactTime
            }
        drawOpponent(&gc, cue: active, now: now)
        drawTable(&gc)

        for cue in cues {
            let t = now - cue.contactTime
            if let p = cue.stroke.ballPosition(at: t) {
                drawBall(&gc, at: p, stroke: cue.stroke, t: t)
            }
            drawBounceMark(&gc, stroke: cue.stroke, t: t)
        }
    }

    // MARK: Scene

    private func drawFloor(_ gc: inout GraphicsContext) {
        let floorTop = camera.point(Vec3(0, Self.floorY, 6)).y
        let rect = CGRect(x: 0, y: floorTop, width: size.width, height: size.height - floorTop)
        gc.fill(Path(rect), with: .linearGradient(
            Gradient(colors: [Color(red: 0.16, green: 0.12, blue: 0.1), Color(red: 0.28, green: 0.2, blue: 0.15)]),
            startPoint: CGPoint(x: 0, y: floorTop), endPoint: CGPoint(x: 0, y: size.height)))
    }

    private func drawTable(_ gc: inout GraphicsContext) {
        let w = Table.halfWidth, l = Table.length
        let corners = [Vec3(-w, 0, 0), Vec3(w, 0, 0), Vec3(w, 0, l), Vec3(-w, 0, l)].map(camera.point)
        var top = Path()
        top.addLines(corners)
        top.closeSubpath()

        // Front face of the table, so it reads as a solid object.
        let thickness = 0.03
        var front = Path()
        front.addLines([Vec3(-w, 0, 0), Vec3(w, 0, 0), Vec3(w, -thickness, 0), Vec3(-w, -thickness, 0)].map(camera.point))
        front.closeSubpath()
        gc.fill(front, with: .color(Color(red: 0.05, green: 0.15, blue: 0.3)))

        gc.fill(top, with: .color(Color(red: 0.1, green: 0.32, blue: 0.62)))
        let lineWidth = max(2, camera.scale(atZ: 1) * 0.02)
        gc.stroke(top, with: .color(.white), lineWidth: lineWidth)
        var centre = Path()
        centre.move(to: camera.point(Vec3(0, 0, 0)))
        centre.addLine(to: camera.point(Vec3(0, 0, l)))
        gc.stroke(centre, with: .color(.white.opacity(0.8)), lineWidth: lineWidth * 0.5)

        // Net
        let nw = w + Table.netOverhang, z = Table.netZ, h = Table.netHeight
        var net = Path()
        net.addLines([Vec3(-nw, 0, z), Vec3(nw, 0, z), Vec3(nw, h, z), Vec3(-nw, h, z)].map(camera.point))
        net.closeSubpath()
        gc.fill(net, with: .color(.black.opacity(0.45)))
        var netTop = Path()
        netTop.move(to: camera.point(Vec3(-nw, h, z)))
        netTop.addLine(to: camera.point(Vec3(nw, h, z)))
        gc.stroke(netTop, with: .color(.white), lineWidth: lineWidth)
    }

    // MARK: Opponent

    private func drawOpponent(_ gc: inout GraphicsContext, cue: OpponentCue?, now: Double) {
        let z = Self.opponentZ
        let s = camera.scale(atZ: z)
        let t = cue.map { now - $0.contactTime } ?? -10
        let side = cue?.stroke.side ?? -1
        let bodyX = side * 0.22 * (cue?.stroke.stepAmount(at: t) ?? 0)

        let skin = Color(red: 0.93, green: 0.8, blue: 0.68)
        let shirt = Color(red: 0.95, green: 0.95, blue: 0.97)
        let shorts = Color(red: 0.15, green: 0.15, blue: 0.2)

        // Legs (mostly hidden by the table, but visible to the sides).
        let hip = Vec3(bodyX, 0.05, z)
        for foot in [-0.22, 0.22] {
            limb(&gc, from: hip, to: Vec3(bodyX + foot, Self.floorY, z), width: 0.12 * s, color: shorts)
        }
        // Torso, leaning slightly forward.
        let neck = Vec3(bodyX, 0.62, z - 0.08)
        limb(&gc, from: hip, to: neck, width: 0.34 * s, color: shirt)
        // Head
        let head = camera.point(Vec3(bodyX, 0.8, z - 0.1))
        let r = 0.11 * s
        gc.fill(Path(ellipseIn: CGRect(x: head.x - r, y: head.y - r, width: 2 * r, height: 2 * r)), with: .color(skin))

        // Free arm
        let freeShoulder = Vec3(bodyX - side * 0.19, 0.58, z - 0.05)
        limb(&gc, from: freeShoulder, to: Vec3(bodyX - side * 0.32, 0.25, z - 0.25), width: 0.08 * s, color: skin)

        // Playing arm and racket
        let shoulder = Vec3(bodyX + side * 0.19, 0.58, z - 0.05)
        let hand = cue?.stroke.racketPosition(at: t) ?? Vec3(side * 0.22, 0.18, 3.3)

        // Motion trail during the fast part of the swing, so the swing direction reads from far away.
        if let stroke = cue?.stroke, t > -OpponentStroke.windup, t < OpponentStroke.followThrough {
            for k in 1...5 {
                let past = stroke.racketPosition(at: t - Double(k) * 0.025)
                let p = camera.point(past)
                let rr = 0.09 * camera.scale(atZ: past.z)
                gc.fill(Path(ellipseIn: CGRect(x: p.x - rr, y: p.y - rr, width: 2 * rr, height: 2 * rr)),
                        with: .color(.red.opacity(0.28 - Double(k) * 0.045)))
            }
        }

        limb(&gc, from: shoulder, to: hand, width: 0.08 * s, color: skin)
        let blade = camera.point(hand + Vec3(side * 0.05, 0.08, 0))
        let handle = camera.point(hand)
        var grip = Path()
        grip.move(to: handle)
        grip.addLine(to: blade)
        let rs = camera.scale(atZ: hand.z)
        gc.stroke(grip, with: .color(Color(red: 0.55, green: 0.35, blue: 0.2)), lineWidth: 0.035 * rs)
        let rr = 0.09 * rs
        gc.fill(Path(ellipseIn: CGRect(x: blade.x - rr, y: blade.y - rr, width: 2 * rr, height: 2 * rr)),
                with: .color(Color(red: 0.85, green: 0.1, blue: 0.12)))
    }

    private func limb(_ gc: inout GraphicsContext, from a: Vec3, to b: Vec3, width: CGFloat, color: Color) {
        var path = Path()
        path.move(to: camera.point(a))
        path.addLine(to: camera.point(b))
        gc.stroke(path, with: .color(color), style: StrokeStyle(lineWidth: width, lineCap: .round))
    }

    // MARK: Ball

    private func drawBall(_ gc: inout GraphicsContext, at p: Vec3, stroke: OpponentStroke, t: Double) {
        let s = camera.scale(atZ: p.z)
        // Exaggerated size so the ball is easy to follow on a small screen.
        let r = max(6, 0.05 * s)

        // Shadow on the table (only while above it).
        if p.z > 0, abs(p.x) < Table.halfWidth {
            let sp = camera.point(Vec3(p.x, 0, p.z))
            gc.fill(Path(ellipseIn: CGRect(x: sp.x - r, y: sp.y - r * 0.35, width: 2 * r, height: r * 0.7)),
                    with: .color(.black.opacity(0.35)))
        }

        let c = camera.point(p)
        let disc = Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: 2 * r, height: 2 * r))
        gc.fill(disc, with: .color(Color(red: 1, green: 0.62, blue: 0.15)))

        // A stripe that rolls over the ball: down the front face for topspin, up for backspin.
        let angle = stroke.spinRate * t
        let phase = angle.truncatingRemainder(dividingBy: .pi * 2)
        let normalized = phase < 0 ? phase + .pi * 2 : phase
        if stroke.spinRate != 0, normalized < .pi {
            let offset = -cos(normalized) * r
            var band = Path()
            let halfWidth = (max(0, r * r - offset * offset)).squareRoot()
            band.move(to: CGPoint(x: c.x - halfWidth, y: c.y + offset))
            band.addLine(to: CGPoint(x: c.x + halfWidth, y: c.y + offset))
            gc.stroke(band, with: .color(Color(red: 0.6, green: 0.25, blue: 0.0)), lineWidth: max(2, r * 0.3))
        }
    }

    private func drawBounceMark(_ gc: inout GraphicsContext, stroke: OpponentStroke, t: Double) {
        let since = t - stroke.flightTime
        guard since >= 0, since < 0.4 else { return }
        let p = camera.point(stroke.bounce)
        let s = camera.scale(atZ: stroke.bounce.z)
        let grow = 1 + since * 2
        let w = 0.12 * s * grow, h = w * 0.35
        gc.stroke(Path(ellipseIn: CGRect(x: p.x - w, y: p.y - h, width: 2 * w, height: 2 * h)),
                  with: .color(.white.opacity(0.7 * (1 - since / 0.4))), lineWidth: 2)
    }
}
