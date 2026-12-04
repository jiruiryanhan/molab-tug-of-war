import SwiftUI

/// Draws one `RenderFrame` through its camera. Pure drawing, no state.
/// Ink is `.primary`, so the field reads in light and dark mode.
struct GameCanvas: View {
    let frame: RenderFrame
    let avatars: [String: UIImage]

    var body: some View {
        Canvas(rendersAsynchronously: false) { ctx, size in
            let cam = frame.camera
            let z = cam.zoom
            let ink = Color.primary
            let paper = Color(.systemBackground)
            func S(_ p: CGPoint) -> CGPoint { cam.toScreen(p, in: size) }
            func circle(_ c: CGPoint, _ r: CGFloat) -> Path {
                Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: 2 * r, height: 2 * r))
            }

            let centre = S(.zero)

            // My team's half of the field.
            let mine = Palette.color(frame.myTeam)
            if frame.myTeam == .red {
                ctx.fill(Path(CGRect(x: 0, y: 0, width: centre.x, height: size.height)),
                         with: .color(mine.opacity(0.12)))
            } else {
                ctx.fill(Path(CGRect(x: centre.x, y: 0, width: size.width - centre.x, height: size.height)),
                         with: .color(mine.opacity(0.12)))
            }

            // Goal lines.
            for team in [Team.red, Team.blue] {
                let gx = team.pullSign * GameConfig.goalDistance
                let p = S(CGPoint(x: gx, y: 0))
                var path = Path()
                path.move(to: CGPoint(x: p.x, y: 0))
                path.addLine(to: CGPoint(x: p.x, y: size.height))
                ctx.stroke(path, with: .color(Palette.color(team).opacity(0.6)),
                           style: StrokeStyle(lineWidth: 2, dash: [8, 6]))
                ctx.draw(Text("\(team.title.uppercased()) GOAL")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(Palette.color(team)),
                         at: CGPoint(x: p.x, y: size.height * 0.5 + 70 * z + 18))
            }

            // Centre line.
            var mid = Path()
            mid.move(to: CGPoint(x: centre.x, y: 0))
            mid.addLine(to: CGPoint(x: centre.x, y: size.height))
            ctx.stroke(mid, with: .color(ink.opacity(0.45)), style: StrokeStyle(lineWidth: 2, dash: [5, 5]))

            // Rope.
            let xs = frame.dots.map { $0.position.x }
            let left = (xs.min() ?? -GameConfig.linearGap) - 30
            let right = (xs.max() ?? GameConfig.linearGap) + 30
            var rope = Path()
            rope.move(to: S(CGPoint(x: left, y: 0)))
            rope.addLine(to: S(CGPoint(x: right, y: 0)))
            ctx.stroke(rope, with: .color(ink), style: StrokeStyle(lineWidth: 8 * z, lineCap: .round))

            // Knot.
            let knot = S(CGPoint(x: frame.ropeX, y: 0))
            ctx.fill(circle(knot, 10 * z), with: .color(paper))
            ctx.stroke(circle(knot, 10 * z), with: .color(ink), lineWidth: 3 * z)

            // Dots.
            for d in frame.dots {
                let p = S(d.position)
                let r = GameConfig.dotRadius * z
                let color = Palette.color(d.team)
                let rect = CGRect(x: p.x - r, y: p.y - r, width: 2 * r, height: 2 * r)
                if d.isMe {
                    ctx.fill(circle(p, r + 8 * z), with: .color(color.opacity(0.25)))
                }
                ctx.fill(Path(ellipseIn: rect), with: .color(color.opacity(0.3)))
                if let img = avatars[d.id] {
                    var layer = ctx
                    layer.clip(to: Path(ellipseIn: rect.insetBy(dx: 2 * z, dy: 2 * z)))
                    layer.draw(Image(uiImage: img), in: rect)
                } else {
                    ctx.draw(Text(d.initials)
                                .font(.system(size: r * 0.8, weight: .semibold, design: .rounded))
                                .foregroundStyle(ink), at: p)
                }
                ctx.stroke(Path(ellipseIn: rect), with: .color(color), lineWidth: 4 * z)
                if !d.isMe && z > 0.45 {
                    ctx.draw(Text(d.name).font(.caption2).foregroundStyle(Color.secondary),
                             at: CGPoint(x: p.x, y: p.y + r + 11))
                }
            }

            // "TUG!" arrow next to my dot, pointing the way I pull.
            if let me = frame.dots.first(where: { $0.isMe }),
               frame.status == .playing || frame.status == .countdown {
                let d = cam.toScreen(direction: frame.pullDirectionWorld)
                let p = S(me.position)
                let r = GameConfig.dotRadius * z
                let pulse = frame.tugPulse
                let lift = r + 46 + pulse * 6
                let anchor = CGPoint(x: p.x, y: p.y - lift < 40 ? p.y + lift : p.y - lift)
                let len = 40 + frame.myYank * 18 + pulse * 10
                let end = CGPoint(x: anchor.x + d.dx * len, y: anchor.y + d.dy * len)
                var arrow = Path()
                arrow.move(to: anchor)
                arrow.addLine(to: end)
                let hs = 11.0
                let perp = CGVector(dx: -d.dy, dy: d.dx)
                arrow.move(to: end)
                arrow.addLine(to: CGPoint(x: end.x - d.dx * hs + perp.dx * hs * 0.7,
                                          y: end.y - d.dy * hs + perp.dy * hs * 0.7))
                arrow.move(to: end)
                arrow.addLine(to: CGPoint(x: end.x - d.dx * hs - perp.dx * hs * 0.7,
                                          y: end.y - d.dy * hs - perp.dy * hs * 0.7))
                ctx.stroke(arrow, with: .color(ink),
                           style: StrokeStyle(lineWidth: 3, lineCap: .round, lineJoin: .round))
                let label = CGPoint(x: anchor.x - d.dx * 34, y: anchor.y - d.dy * 34)
                ctx.draw(Text("TUG!")
                            .font(.system(size: 21 + pulse * 5, weight: .bold, design: .rounded))
                            .foregroundStyle(ink), at: label)
            }
        }
    }
}
