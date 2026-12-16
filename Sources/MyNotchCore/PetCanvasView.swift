import SwiftUI
import AppKit

/// Специальный NSHostingView, который перехватывает мышь ТОЛЬКО прямо над питомцем или мячиком,
/// а в остальных 99% прозрачной области пропускает клики сквозь окно в меню macOS и приложения под ним.
public final class PetInteractiveHostingView<Content: View>: NSHostingView<Content> {
    public override func hitTest(_ point: NSPoint) -> NSView? {
        // point в координатах superview (origin снизу слева); переводим в локальные сверху вниз
        let local = convert(point, from: superview)
        let topDown = CGPoint(x: local.x, y: bounds.height - local.y)
        guard PetWorldService.shared.isInteractiveTarget(at: topDown) else {
            return nil
        }
        return super.hitTest(point)
    }

    public override func acceptsFirstMouse(for event: NSEvent?) -> Bool {
        true
    }
}

/// Прозрачный интерактивный холст вокруг динамического острова (можно гладить питомцев и бросать мячик мышкой).
public struct PetOverlayView: View {
    @ObservedObject var m: Model

    public init(m: Model) {
        self.m = m
    }

    public var body: some View {
        if m.petSelection.isEnabled {
            TimelineView(.animation(minimumInterval: 1.0 / 30.0, paused: !m.petSelection.isEnabled)) { ctx in
                let t = ctx.date.timeIntervalSinceReferenceDate
                let audioFrame = AudioBeatService.shared.currentFrame(at: t, active: m.nowPlaying?.playing == true)
                let snap = PetWorldService.shared.advanceAndRead(at: t, beatPulse: audioFrame.beatPulse)
                let geom = PetWorldService.shared.currentGeometry
                let cfg = PetWorldService.shared.currentConfig

                Canvas { gc, _ in
                    PetVectorRenderer.drawScene(
                        in: &gc,
                        snapshot: snap,
                        geometry: geom,
                        config: cfg
                    )
                }
                .frame(width: geom.canvasWidth, height: geom.canvasHeight)
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { val in
                            PetWorldService.shared.beginOrUpdateInteraction(
                                at: val.location,
                                timestamp: Date().timeIntervalSinceReferenceDate
                            )
                        }
                        .onEnded { _ in
                            PetWorldService.shared.endBallDrag()
                        }
                )
            }
        } else {
            Color.clear.frame(width: 1, height: 1)
        }
    }
}

/// Живой мини-предпросмотр сцены питомцев прямо внутри карточки настроек.
public struct PetSettingsPreviewView: View {
    @ObservedObject var m: Model

    public init(m: Model) {
        self.m = m
    }

    public var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 24.0, paused: !m.petSelection.isEnabled)) { ctx in
            let t = ctx.date.timeIntervalSinceReferenceDate
            ZStack {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [
                                Color(red: 0.10, green: 0.12, blue: 0.17),
                                Color(red: 0.05, green: 0.06, blue: 0.09),
                            ],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .stroke(Color.white.opacity(0.12), lineWidth: 0.8)
                    )

                if !m.petSelection.isEnabled {
                    Text("Питомцы выключены. Выберите персонажа или всю компанию ниже.")
                        .font(.footnote)
                        .foregroundColor(.white.opacity(0.65))
                } else {
                    Canvas { gc, sz in
                        let miniIslandW: CGFloat = 150
                        let miniIslandH: CGFloat = 28
                        let islandX = (sz.width - miniIslandW) / 2
                        let notchRect = CGRect(x: islandX, y: 0, width: miniIslandW, height: miniIslandH)
                        let notchPath = NotchShape(topRadius: 5, bottomRadius: 11).path(in: notchRect)
                        gc.fill(notchPath, with: .color(.black))
                        gc.stroke(notchPath, with: .color(.white.opacity(0.18)), lineWidth: 0.8)

                        var menuLine = Path()
                        menuLine.move(to: CGPoint(x: 0, y: miniIslandH))
                        menuLine.addLine(to: CGPoint(x: islandX, y: miniIslandH))
                        menuLine.move(to: CGPoint(x: islandX + miniIslandW, y: miniIslandH))
                        menuLine.addLine(to: CGPoint(x: sz.width, y: miniIslandH))
                        gc.stroke(menuLine, with: .color(.white.opacity(0.12)), lineWidth: 0.7)

                        let scale = CGFloat(m.petScale)
                        let sel = m.petSelection
                        let lanternOn = m.isNightLanternLit

                        if m.petPropsEnabled {
                            if sel.hasDoghouse {
                                PetVectorRenderer.drawDoghouse(in: &gc, x: islandX - 102, groundY: miniIslandH, lanternLit: lanternOn, scale: scale)
                            }
                            if sel.hasCat {
                                PetVectorRenderer.drawCatScratchingPost(
                                    in: &gc,
                                    x: islandX + miniIslandW + 102,
                                    groundY: miniIslandH,
                                    pomAngle: sin(t * 3.4) * 0.35,
                                    scale: scale
                                )
                            }
                            if sel.hasParrot {
                                PetVectorRenderer.drawParrotPerch(in: &gc, x: islandX + miniIslandW + 30, groundY: miniIslandH, scale: scale)
                            }
                        }

                        if m.petFoodEnabled {
                            if sel.hasDoghouse {
                                let bx = (sel.hasCat || sel.hasParrot) ? (islandX - 56) : (islandX + miniIslandW + 58)
                                PetVectorRenderer.drawBowl(in: &gc, x: bx, groundY: miniIslandH, fill: 0.85, food: m.petFood, isCat: false, scale: scale)
                            }
                            if sel.hasCat || sel.hasParrot {
                                let bx = sel.hasDoghouse ? (islandX + miniIslandW + 56) : (islandX - 58)
                                PetVectorRenderer.drawBowl(in: &gc, x: bx, groundY: miniIslandH, fill: 0.85, food: m.petFood, isCat: true, scale: scale)
                            }
                        }

                        let floorY = miniIslandH + 36
                        if m.petBallEnabled {
                            let ballX = sz.width / 2 + CGFloat(sin(t * 1.9)) * 48
                            let bounce = abs(CGFloat(sin(t * 4.2))) * 7
                            PetVectorRenderer.drawBall(in: &gc, x: ballX, y: floorY - 5.2 - bounce, rotation: t * 3.0, scale: scale)
                        }

                        let speciesList = sel.activeSpecies
                        for (idx, sp) in speciesList.enumerated() {
                            let spread = CGFloat(idx - speciesList.count / 2) * 42
                            let phase = t * (1.2 + Double(idx) * 0.22) + Double(idx)
                            let px = sz.width / 2 + spread + CGFloat(sin(phase)) * 18
                            var actor = PetActor(species: sp, x: px, y: floorY, facingRight: cos(phase) >= 0)
                            actor.walkPhase = t * 8.0 + Double(idx)
                            actor.tailPhase = t * 10.0
                            actor.wingFlapPhase = t * 14.0
                            PetVectorRenderer.drawPet(in: &gc, pet: actor, scale: scale)
                        }
                    }
                }
            }
            .frame(height: 86)
        }
    }
}

// MARK: - Crisp Retina Vector Renderer (5 Pets + Night Lantern + Props)

public enum PetVectorRenderer {
    public static func drawScene(
        in gc: inout GraphicsContext,
        snapshot: PetWorldSnapshot,
        geometry: PetPerimeterGeometry,
        config: PetWorldConfig
    ) {
        let scale = max(0.75, min(1.45, config.scale))
        let sel = config.selection

        if config.propsEnabled {
            if sel.hasDoghouse {
                let hx = geometry.dogHomeX(selection: sel)
                drawDoghouse(in: &gc, x: hx, groundY: geometry.groundY(at: hx), lanternLit: config.nightLanternOn, scale: scale)
            }
            if sel.hasCat {
                let cx = geometry.catHomeX(selection: sel)
                drawCatScratchingPost(
                    in: &gc,
                    x: cx,
                    groundY: geometry.groundY(at: cx),
                    pomAngle: snapshot.pomPomAngle,
                    scale: scale
                )
            }
            if sel.hasParrot {
                let px = geometry.parrotPerchX
                drawParrotPerch(in: &gc, x: px, groundY: geometry.groundY(at: px), scale: scale)
            }
        }

        if config.foodEnabled {
            if sel.hasDoghouse {
                let bx = geometry.bowlX(for: .dog, selection: sel)
                drawBowl(
                    in: &gc,
                    x: bx,
                    groundY: geometry.groundY(at: bx),
                    fill: snapshot.dogBowlFill,
                    food: config.foodKind,
                    isCat: false,
                    scale: scale
                )
            }
            if sel.hasCat || sel.hasParrot {
                let bx = geometry.bowlX(for: .cat, selection: sel)
                drawBowl(
                    in: &gc,
                    x: bx,
                    groundY: geometry.groundY(at: bx),
                    fill: snapshot.catBowlFill,
                    food: config.foodKind,
                    isCat: true,
                    scale: scale
                )
            }
        }

        for pet in snapshot.pets {
            drawPet(in: &gc, pet: pet, scale: scale)
        }

        if config.ballEnabled {
            drawBall(
                in: &gc,
                x: snapshot.ball.x,
                y: snapshot.ball.y,
                rotation: snapshot.ball.rotation,
                scale: scale
            )
        }

        for p in snapshot.particles {
            let alpha = max(0, 1.0 - p.age / max(0.1, p.life))
            let color: Color = {
                if p.text == "♥" { return Color(red: 1.0, green: 0.38, blue: 0.48) }
                if p.text == "♪" { return Color(red: 0.35, green: 0.92, blue: 0.72) }
                if p.text == "⚑" { return Color(red: 1.0, green: 0.78, blue: 0.22) }
                return .white
            }()
            let txt = Text(p.text)
                .font(.system(size: 9.8 * scale, weight: .bold, design: .rounded))
                .foregroundColor(color.opacity(alpha))
            gc.draw(txt, at: CGPoint(x: p.x, y: p.y))
        }
    }

    public static func drawPet(in gc: inout GraphicsContext, pet: PetActor, scale: CGFloat) {
        switch pet.species {
        case .dog: drawDog(in: &gc, pet: pet, scale: scale)
        case .cat: drawCat(in: &gc, pet: pet, scale: scale)
        case .parrot: drawParrot(in: &gc, pet: pet, scale: scale)
        case .fox: drawFox(in: &gc, pet: pet, scale: scale)
        case .robodog: drawRoboDog(in: &gc, pet: pet, scale: scale)
        }
    }

    // MARK: Props: Doghouse + Warm Night Lantern, Scratching Post, Parrot Perch, Bowls, Ball

    public static func drawDoghouse(in gc: inout GraphicsContext, x: CGFloat, groundY: CGFloat, lanternLit: Bool = false, scale: CGFloat) {
        gc.drawLayer { ctx in
            ctx.translateBy(x: x, y: groundY)
            ctx.scaleBy(x: scale, y: scale)

            let outline = Color.black.opacity(0.60)
            let wood = Color(red: 0.80, green: 0.56, blue: 0.34)
            let roofColor = Color(red: 0.76, green: 0.24, blue: 0.22)
            let doorDark = Color(red: 0.12, green: 0.09, blue: 0.08)

            // Тёплое золотистое свечение ночного фонарика вокруг будки
            if lanternLit {
                let glowRect = CGRect(x: -4.0, y: -26.0, width: 32, height: 30)
                ctx.fill(
                    Path(ellipseIn: glowRect),
                    with: .radialGradient(
                        Gradient(colors: [
                            Color(red: 1.0, green: 0.76, blue: 0.26).opacity(0.50),
                            Color(red: 1.0, green: 0.62, blue: 0.14).opacity(0.0),
                        ]),
                        center: CGPoint(x: 12.5, y: -10.5),
                        startRadius: 1,
                        endRadius: 16
                    )
                )
            }

            ctx.fill(Path(ellipseIn: CGRect(x: -13, y: -2, width: 26, height: 3.5)), with: .color(.black.opacity(0.28)))

            let wallRect = CGRect(x: -10.5, y: -14.5, width: 21, height: 14.5)
            let wallPath = Path(roundedRect: wallRect, cornerRadius: 2.0)
            ctx.fill(wallPath, with: .color(wood))
            ctx.stroke(wallPath, with: .color(outline), lineWidth: 0.9)

            var door = Path()
            door.move(to: CGPoint(x: -4.5, y: 0))
            door.addLine(to: CGPoint(x: -4.5, y: -6.5))
            door.addArc(center: CGPoint(x: 0, y: -6.5), radius: 4.5, startAngle: .degrees(180), endAngle: .degrees(0), clockwise: false)
            door.addLine(to: CGPoint(x: 4.5, y: 0))
            door.closeSubpath()
            ctx.fill(door, with: .color(lanternLit ? Color(red: 0.34, green: 0.22, blue: 0.10) : doorDark))

            var roof = Path()
            roof.move(to: CGPoint(x: -13.5, y: -13.2))
            roof.addLine(to: CGPoint(x: 0, y: -23.0))
            roof.addLine(to: CGPoint(x: 13.5, y: -13.2))
            roof.addLine(to: CGPoint(x: 11.2, y: -11.4))
            roof.addLine(to: CGPoint(x: 0, y: -19.5))
            roof.addLine(to: CGPoint(x: -11.2, y: -11.4))
            roof.closeSubpath()
            ctx.fill(roof, with: .color(roofColor))
            ctx.stroke(roof, with: .color(outline), lineWidth: 0.85)

            // Косточка над дверью
            let boneBar = Path(roundedRect: CGRect(x: -3.2, y: -14.2, width: 6.4, height: 1.8), cornerRadius: 0.9)
            ctx.fill(boneBar, with: .color(.white.opacity(0.92)))
            ctx.fill(Path(ellipseIn: CGRect(x: -4.3, y: -14.8, width: 2.2, height: 2.8)), with: .color(.white.opacity(0.92)))
            ctx.fill(Path(ellipseIn: CGRect(x: 2.1, y: -14.8, width: 2.2, height: 2.8)), with: .color(.white.opacity(0.92)))

            // Маленький подвесной фонарик под правым скатом крыши
            var hook = Path()
            hook.move(to: CGPoint(x: 12.2, y: -12.2))
            hook.addLine(to: CGPoint(x: 12.5, y: -9.8))
            ctx.stroke(hook, with: .color(outline), lineWidth: 0.8)

            let lampRect = CGRect(x: 10.9, y: -9.8, width: 3.2, height: 4.2)
            let lampColor = lanternLit
                ? Color(red: 1.0, green: 0.84, blue: 0.32)
                : Color.white.opacity(0.28)
            ctx.fill(Path(roundedRect: lampRect, cornerRadius: 0.9), with: .color(lampColor))
            ctx.stroke(Path(roundedRect: lampRect, cornerRadius: 0.9), with: .color(outline), lineWidth: 0.65)
        }
    }

    public static func drawParrotPerch(in gc: inout GraphicsContext, x: CGFloat, groundY: CGFloat, scale: CGFloat) {
        gc.drawLayer { ctx in
            ctx.translateBy(x: x, y: groundY)
            ctx.scaleBy(x: scale, y: scale)
            let wood = Color(red: 0.68, green: 0.46, blue: 0.26)
            let outline = Color.black.opacity(0.55)

            let stem = Path(roundedRect: CGRect(x: -1.4, y: -14.0, width: 2.8, height: 14.0), cornerRadius: 1.0)
            ctx.fill(stem, with: .color(wood))
            ctx.stroke(stem, with: .color(outline), lineWidth: 0.7)

            let bar = Path(roundedRect: CGRect(x: -7.5, y: -15.5, width: 15.0, height: 2.6), cornerRadius: 1.3)
            ctx.fill(bar, with: .color(wood))
            ctx.stroke(bar, with: .color(outline), lineWidth: 0.7)
        }
    }

    public static func drawCatScratchingPost(
        in gc: inout GraphicsContext,
        x: CGFloat,
        groundY: CGFloat,
        pomAngle: Double,
        scale: CGFloat
    ) {
        gc.drawLayer { ctx in
            ctx.translateBy(x: x, y: groundY)
            ctx.scaleBy(x: scale, y: scale)

            let outline = Color.black.opacity(0.55)
            let plush = Color(red: 0.25, green: 0.30, blue: 0.38)
            let sisal = Color(red: 0.82, green: 0.68, blue: 0.46)

            let basePath = Path(roundedRect: CGRect(x: -11, y: -3.2, width: 22, height: 3.2), cornerRadius: 1.6)
            ctx.fill(basePath, with: .color(plush))
            ctx.stroke(basePath, with: .color(outline), lineWidth: 0.8)

            let postPath = Path(roundedRect: CGRect(x: -3.0, y: -19.5, width: 6.0, height: 16.5), cornerRadius: 1.2)
            ctx.fill(postPath, with: .color(sisal))
            ctx.stroke(postPath, with: .color(outline), lineWidth: 0.8)

            for yOff in stride(from: -17.0, through: -5.0, by: 3.0) {
                var rope = Path()
                rope.move(to: CGPoint(x: -2.8, y: yOff))
                rope.addLine(to: CGPoint(x: 2.8, y: yOff + 1.2))
                ctx.stroke(rope, with: .color(Color(red: 0.60, green: 0.46, blue: 0.26)), lineWidth: 0.75)
            }

            let perchPath = Path(roundedRect: CGRect(x: -9.5, y: -22.5, width: 19, height: 3.4), cornerRadius: 1.7)
            ctx.fill(perchPath, with: .color(plush))
            ctx.stroke(perchPath, with: .color(outline), lineWidth: 0.8)

            let anchor = CGPoint(x: -8.2, y: -19.2)
            let stringLen: CGFloat = 8.0
            let bobX = anchor.x + sin(CGFloat(pomAngle)) * stringLen
            let bobY = anchor.y + cos(CGFloat(pomAngle)) * stringLen

            var thread = Path()
            thread.move(to: anchor)
            thread.addLine(to: CGPoint(x: bobX, y: bobY))
            ctx.stroke(thread, with: .color(.white.opacity(0.75)), lineWidth: 0.8)

            let pomRect = CGRect(x: bobX - 2.6, y: bobY - 2.6, width: 5.2, height: 5.2)
            ctx.fill(Path(ellipseIn: pomRect), with: .color(Color(red: 0.98, green: 0.42, blue: 0.56)))
            ctx.stroke(Path(ellipseIn: pomRect), with: .color(outline), lineWidth: 0.6)
        }
    }

    public static func drawBowl(
        in gc: inout GraphicsContext,
        x: CGFloat,
        groundY: CGFloat,
        fill: Double,
        food: PetFoodKind,
        isCat: Bool,
        scale: CGFloat
    ) {
        gc.drawLayer { ctx in
            ctx.translateBy(x: x, y: groundY)
            ctx.scaleBy(x: scale, y: scale)

            let outline = Color.black.opacity(0.58)
            let bowlColor = isCat
                ? Color(red: 0.92, green: 0.38, blue: 0.48)
                : Color(red: 0.26, green: 0.62, blue: 0.88)

            if fill > 0.08 {
                let h = CGFloat(min(1.0, fill)) * 3.8
                switch food {
                case .kibble:
                    let mound = Path(ellipseIn: CGRect(x: -5.4, y: -3.8 - h * 0.7, width: 10.8, height: h + 2.4))
                    ctx.fill(mound, with: .color(food.fillColor))
                case .meat:
                    let steak = Path(ellipseIn: CGRect(x: -5.2, y: -4.4 - h * 0.6, width: 10.4, height: h + 2.6))
                    ctx.fill(steak, with: .color(food.fillColor))
                    if fill > 0.35 {
                        var bone = Path(roundedRect: CGRect(x: 1.2, y: -6.8, width: 4.5, height: 1.6), cornerRadius: 0.8)
                        bone.addEllipse(in: CGRect(x: 4.8, y: -7.5, width: 2.2, height: 2.8))
                        ctx.fill(bone, with: .color(.white.opacity(0.95)))
                    }
                case .fish:
                    var fish = Path()
                    fish.addEllipse(in: CGRect(x: -5.2, y: -4.6 - h * 0.5, width: 8.6, height: h + 2.2))
                    fish.move(to: CGPoint(x: 3.0, y: -4.2))
                    fish.addLine(to: CGPoint(x: 6.2, y: -6.5))
                    fish.addLine(to: CGPoint(x: 5.8, y: -3.2))
                    fish.closeSubpath()
                    ctx.fill(fish, with: .color(food.fillColor))
                case .milk:
                    let milk = Path(ellipseIn: CGRect(x: -5.5, y: -4.4, width: 11.0, height: 2.6))
                    ctx.fill(milk, with: .color(food.fillColor))
                }
            }

            var bowl = Path()
            bowl.move(to: CGPoint(x: -6.2, y: -4.2))
            bowl.addLine(to: CGPoint(x: 6.2, y: -4.2))
            bowl.addLine(to: CGPoint(x: 7.6, y: 0))
            bowl.addLine(to: CGPoint(x: -7.6, y: 0))
            bowl.closeSubpath()
            ctx.fill(bowl, with: .color(bowlColor))
            ctx.stroke(bowl, with: .color(outline), lineWidth: 0.8)
        }
    }

    public static func drawBall(in gc: inout GraphicsContext, x: CGFloat, y: CGFloat, rotation: Double, scale: CGFloat) {
        gc.drawLayer { ctx in
            ctx.translateBy(x: x, y: y)
            ctx.scaleBy(x: scale, y: scale)
            ctx.rotate(by: .radians(rotation))

            let r: CGFloat = 5.0
            let circle = Path(ellipseIn: CGRect(x: -r, y: -r, width: r * 2, height: r * 2))
            ctx.fill(circle, with: .color(Color(red: 1.0, green: 0.80, blue: 0.18)))

            var stripe = Path()
            stripe.move(to: CGPoint(x: -r + 0.8, y: 0))
            stripe.addQuadCurve(to: CGPoint(x: r - 0.8, y: 0), control: CGPoint(x: 0, y: -3.0))
            ctx.stroke(stripe, with: .color(Color(red: 0.95, green: 0.26, blue: 0.32)), lineWidth: 1.8)
            ctx.stroke(circle, with: .color(.black.opacity(0.55)), lineWidth: 0.8)
        }
    }

    // MARK: 1. Dog (Corgi)

    public static func drawDog(in gc: inout GraphicsContext, pet: PetActor, scale: CGFloat) {
        gc.drawLayer { ctx in
            ctx.translateBy(x: pet.x, y: pet.y + pet.perchY + pet.jumpY + pet.danceBounce)
            ctx.scaleBy(x: (pet.facingRight ? 1 : -1) * scale, y: scale)

            let outline = Color.black.opacity(0.62)
            let coat = Color(red: 0.92, green: 0.56, blue: 0.23)
            let cream = Color(red: 0.99, green: 0.96, blue: 0.90)

            ctx.fill(Path(ellipseIn: CGRect(x: -10, y: -1.8, width: 20, height: 3.0)), with: .color(.black.opacity(0.26)))

            if pet.state == .restingAtHome {
                let body = Path(roundedRect: CGRect(x: -9.5, y: -9.0, width: 19, height: 9.0), cornerRadius: 4.5)
                ctx.fill(body, with: .color(coat))
                ctx.stroke(body, with: .color(outline), lineWidth: 0.85)
                let head = Path(ellipseIn: CGRect(x: 2.0, y: -11.5, width: 9.5, height: 8.5))
                ctx.fill(head, with: .color(coat))
                ctx.stroke(head, with: .color(outline), lineWidth: 0.8)
                return
            }

            let isMoving = pet.state == .strolling || pet.state == .chasingBall || pet.state == .goingToBowl || pet.state == .goingHome
            let legSwing = isMoving ? CGFloat(sin(pet.walkPhase)) * 2.8 : 0
            let bodyBounce = isMoving ? abs(CGFloat(cos(pet.walkPhase))) * 1.1 : 0
            let eatDip = pet.state == .eating ? (2.8 + CGFloat(abs(sin(pet.headBob))) * 2.2) : 0

            let wag = CGFloat(sin(pet.tailPhase)) * 2.8
            var tail = Path()
            tail.move(to: CGPoint(x: -8.5, y: -9.5 - bodyBounce))
            tail.addQuadCurve(to: CGPoint(x: -13.5, y: -15.0 + wag - bodyBounce), control: CGPoint(x: -13.0, y: -10.5 - bodyBounce))
            ctx.stroke(tail, with: .color(coat), style: StrokeStyle(lineWidth: 3.4, lineCap: .round))

            for (lx, swing) in [(-6.5, legSwing), (-3.5, -legSwing), (3.2, -legSwing), (6.0, legSwing)] {
                let legPath = Path(roundedRect: CGRect(x: lx + swing * 0.45 - 1.4, y: -5.2, width: 2.8, height: 5.2), cornerRadius: 1.2)
                ctx.fill(legPath, with: .color(cream))
                ctx.stroke(legPath, with: .color(outline), lineWidth: 0.7)
            }

            let bodyPath = Path(roundedRect: CGRect(x: -9.0, y: -12.6 - bodyBounce, width: 17.5, height: 8.6), cornerRadius: 4.2)
            ctx.fill(bodyPath, with: .color(coat))
            ctx.fill(Path(ellipseIn: CGRect(x: 2.2, y: -11.5 - bodyBounce, width: 6.8, height: 7.2)), with: .color(cream))
            ctx.stroke(bodyPath, with: .color(outline), lineWidth: 0.85)

            let headY = -18.2 - bodyBounce + eatDip
            let headPath = Path(roundedRect: CGRect(x: 2.5, y: headY, width: 10.2, height: 9.2), cornerRadius: 4.3)

            var ears = Path()
            ears.move(to: CGPoint(x: 3.6, y: headY + 1.5))
            ears.addLine(to: CGPoint(x: 2.2, y: headY - 4.2))
            ears.addLine(to: CGPoint(x: 6.4, y: headY + 0.5))
            ears.closeSubpath()
            ears.move(to: CGPoint(x: 7.6, y: headY + 0.6))
            ears.addLine(to: CGPoint(x: 10.2, y: headY - 4.0))
            ears.addLine(to: CGPoint(x: 11.4, y: headY + 1.8))
            ears.closeSubpath()
            ctx.fill(ears, with: .color(coat))
            ctx.stroke(ears, with: .color(outline), lineWidth: 0.75)

            ctx.fill(headPath, with: .color(coat))
            ctx.stroke(headPath, with: .color(outline), lineWidth: 0.85)

            let muzzle = Path(roundedRect: CGRect(x: 9.4, y: headY + 3.6, width: 5.0, height: 4.0), cornerRadius: 1.8)
            ctx.fill(muzzle, with: .color(cream))
            ctx.stroke(muzzle, with: .color(outline), lineWidth: 0.7)
            ctx.fill(Path(ellipseIn: CGRect(x: 12.8, y: headY + 3.9, width: 2.0, height: 1.7)), with: .color(.black))

            if pet.state == .beingPetted {
                var happyEye = Path()
                happyEye.move(to: CGPoint(x: 7.8, y: headY + 3.5))
                happyEye.addQuadCurve(to: CGPoint(x: 10.4, y: headY + 3.5), control: CGPoint(x: 9.1, y: headY + 1.6))
                ctx.stroke(happyEye, with: .color(.black), lineWidth: 1.0)
            } else {
                ctx.fill(Path(ellipseIn: CGRect(x: 8.6, y: headY + 2.5, width: 1.9, height: 1.9)), with: .color(.black))
            }
        }
    }

    // MARK: 2. Cat (Tuxedo Cat)

    public static func drawCat(in gc: inout GraphicsContext, pet: PetActor, scale: CGFloat) {
        gc.drawLayer { ctx in
            ctx.translateBy(x: pet.x, y: pet.y + pet.perchY + pet.jumpY + pet.danceBounce)
            ctx.scaleBy(x: (pet.facingRight ? 1 : -1) * scale, y: scale)

            let outline = Color.black.opacity(0.65)
            let fur = Color(red: 0.24, green: 0.27, blue: 0.34)
            let whiteBib = Color(red: 0.97, green: 0.97, blue: 0.99)
            let pinkEar = Color(red: 0.96, green: 0.56, blue: 0.64)
            let greenEye = Color(red: 0.35, green: 0.92, blue: 0.58)

            ctx.fill(Path(ellipseIn: CGRect(x: -9, y: -1.6, width: 18, height: 2.8)), with: .color(.black.opacity(0.24)))

            if pet.state == .restingAtHome {
                let loaf = Path(roundedRect: CGRect(x: -8.5, y: -8.2, width: 17.0, height: 8.2), cornerRadius: 4.1)
                ctx.fill(loaf, with: .color(fur))
                ctx.stroke(loaf, with: .color(outline), lineWidth: 0.85)
                return
            }

            if pet.state == .scratchingPost {
                let body = Path(roundedRect: CGRect(x: -5.0, y: -16.5, width: 8.5, height: 14.0), cornerRadius: 4.0)
                ctx.fill(body, with: .color(fur))
                ctx.stroke(body, with: .color(outline), lineWidth: 0.85)
                let paw1Y = -14.5 + CGFloat(sin(pet.scratchPhase)) * 2.6
                let paw2Y = -14.5 - CGFloat(sin(pet.scratchPhase)) * 2.6
                ctx.fill(Path(roundedRect: CGRect(x: 2.2, y: paw1Y, width: 6.2, height: 2.4), cornerRadius: 1.2), with: .color(whiteBib))
                ctx.fill(Path(roundedRect: CGRect(x: 2.2, y: paw2Y, width: 6.2, height: 2.4), cornerRadius: 1.2), with: .color(whiteBib))
                let headPath = Path(roundedRect: CGRect(x: -4.2, y: -23.0, width: 8.8, height: 7.8), cornerRadius: 3.8)
                ctx.fill(headPath, with: .color(fur))
                ctx.stroke(headPath, with: .color(outline), lineWidth: 0.8)
                ctx.fill(Path(ellipseIn: CGRect(x: 1.4, y: -20.5, width: 1.8, height: 1.8)), with: .color(greenEye))
                return
            }

            let isMoving = pet.state == .strolling || pet.state == .chasingBall || pet.state == .goingToBowl || pet.state == .goingHome
            let legSwing = isMoving ? CGFloat(sin(pet.walkPhase)) * 2.6 : 0
            let bodyBounce = isMoving ? abs(CGFloat(cos(pet.walkPhase))) * 0.9 : 0
            let eatDip = pet.state == .eating ? (2.6 + CGFloat(abs(sin(pet.headBob))) * 2.0) : 0

            let sway = CGFloat(sin(pet.tailPhase)) * 2.8
            var tail = Path()
            tail.move(to: CGPoint(x: -7.8, y: -10.2 - bodyBounce))
            tail.addCurve(
                to: CGPoint(x: -11.5 + sway * 0.5, y: -19.5 - bodyBounce),
                control1: CGPoint(x: -13.0, y: -11.5 - bodyBounce),
                control2: CGPoint(x: -14.0, y: -17.0 - bodyBounce)
            )
            ctx.stroke(tail, with: .color(fur), style: StrokeStyle(lineWidth: 2.5, lineCap: .round))

            for (lx, swing) in [(-5.8, legSwing), (-3.0, -legSwing), (2.6, -legSwing), (5.2, legSwing)] {
                let p = Path(roundedRect: CGRect(x: lx + swing * 0.45 - 1.2, y: -5.2, width: 2.4, height: 5.2), cornerRadius: 1.1)
                ctx.fill(p, with: .color(whiteBib))
                ctx.stroke(p, with: .color(outline), lineWidth: 0.65)
            }

            let bodyPath = Path(roundedRect: CGRect(x: -8.0, y: -12.4 - bodyBounce, width: 15.6, height: 8.0), cornerRadius: 4.0)
            ctx.fill(bodyPath, with: .color(fur))
            ctx.fill(Path(ellipseIn: CGRect(x: 2.2, y: -11.2 - bodyBounce, width: 5.4, height: 6.2)), with: .color(whiteBib))
            ctx.stroke(bodyPath, with: .color(outline), lineWidth: 0.85)

            let headY = -18.0 - bodyBounce + eatDip
            var ears = Path()
            ears.move(to: CGPoint(x: 3.0, y: headY + 1.8))
            ears.addLine(to: CGPoint(x: 2.6, y: headY - 3.8))
            ears.addLine(to: CGPoint(x: 6.4, y: headY + 0.6))
            ears.closeSubpath()
            ears.move(to: CGPoint(x: 7.2, y: headY + 0.6))
            ears.addLine(to: CGPoint(x: 10.6, y: headY - 3.8))
            ears.addLine(to: CGPoint(x: 11.0, y: headY + 2.0))
            ears.closeSubpath()
            ctx.fill(ears, with: .color(fur))
            ctx.stroke(ears, with: .color(outline), lineWidth: 0.75)

            let headPath = Path(roundedRect: CGRect(x: 2.4, y: headY, width: 9.4, height: 8.4), cornerRadius: 4.1)
            ctx.fill(headPath, with: .color(fur))
            ctx.stroke(headPath, with: .color(outline), lineWidth: 0.85)
            ctx.fill(Path(ellipseIn: CGRect(x: 8.8, y: headY + 4.2, width: 3.6, height: 2.8)), with: .color(whiteBib))
            ctx.fill(Path(ellipseIn: CGRect(x: 11.0, y: headY + 4.1, width: 1.5, height: 1.3)), with: .color(pinkEar))
            ctx.fill(Path(ellipseIn: CGRect(x: 8.2, y: headY + 2.4, width: 1.9, height: 1.9)), with: .color(greenEye))
        }
    }

    // MARK: 3. Parrot (Emerald & Gold Macaw, Flies Across Island)

    public static func drawParrot(in gc: inout GraphicsContext, pet: PetActor, scale: CGFloat) {
        gc.drawLayer { ctx in
            ctx.translateBy(x: pet.x, y: pet.y + pet.perchY + pet.jumpY + pet.danceBounce)
            ctx.scaleBy(x: (pet.facingRight ? 1 : -1) * scale, y: scale)

            let outline = Color.black.opacity(0.62)
            let green = Color(red: 0.16, green: 0.80, blue: 0.46)
            let wingBlue = Color(red: 0.18, green: 0.56, blue: 0.94)
            let beakGold = Color(red: 1.0, green: 0.76, blue: 0.18)

            // Хвост
            var tail = Path()
            tail.move(to: CGPoint(x: -3.5, y: -6.0))
            tail.addLine(to: CGPoint(x: -10.5, y: -2.0))
            tail.addLine(to: CGPoint(x: -6.5, y: -8.5))
            tail.closeSubpath()
            ctx.fill(tail, with: .color(wingBlue))

            // Тельце птички
            let body = Path(ellipseIn: CGRect(x: -5.5, y: -14.2, width: 11.0, height: 11.2))
            ctx.fill(body, with: .color(green))
            ctx.stroke(body, with: .color(outline), lineWidth: 0.8)

            // Машущее крылышко
            let flap = (pet.state == .flying || pet.state == .beingPetted)
                ? CGFloat(sin(pet.wingFlapPhase)) * 5.5
                : 0.8
            let wing = Path(ellipseIn: CGRect(x: -3.8, y: -12.2 - flap * 0.5, width: 7.2, height: 5.5 + abs(flap) * 0.4))
            ctx.fill(wing, with: .color(wingBlue))
            ctx.stroke(wing, with: .color(outline), lineWidth: 0.65)

            // Хохолок и клюв
            let head = Path(ellipseIn: CGRect(x: -1.5, y: -18.8, width: 8.2, height: 7.6))
            ctx.fill(head, with: .color(green))
            ctx.stroke(head, with: .color(outline), lineWidth: 0.8)

            var beak = Path()
            beak.move(to: CGPoint(x: 5.8, y: -16.2))
            beak.addQuadCurve(to: CGPoint(x: 9.2, y: -13.2), control: CGPoint(x: 9.4, y: -16.0))
            beak.addLine(to: CGPoint(x: 5.4, y: -13.5))
            beak.closeSubpath()
            ctx.fill(beak, with: .color(beakGold))
            ctx.stroke(beak, with: .color(outline), lineWidth: 0.65)

            ctx.fill(Path(ellipseIn: CGRect(x: 3.2, y: -16.4, width: 1.7, height: 1.7)), with: .color(.black))
        }
    }

    // MARK: 4. Fox (Rust-Orange Forest Fox with Fluffy White-Tipped Tail)

    public static func drawFox(in gc: inout GraphicsContext, pet: PetActor, scale: CGFloat) {
        gc.drawLayer { ctx in
            ctx.translateBy(x: pet.x, y: pet.y + pet.perchY + pet.jumpY + pet.danceBounce)
            ctx.scaleBy(x: (pet.facingRight ? 1 : -1) * scale, y: scale)

            let outline = Color.black.opacity(0.62)
            let rust = Color(red: 0.94, green: 0.40, blue: 0.14)
            let snow = Color(red: 0.99, green: 0.98, blue: 0.96)
            let darkBoot = Color(red: 0.16, green: 0.13, blue: 0.12)

            let isMoving = pet.state == .strolling || pet.state == .chasingBall || pet.state == .goingToBowl || pet.state == .goingHome
            let legSwing = isMoving ? CGFloat(sin(pet.walkPhase)) * 2.8 : 0
            let wag = CGFloat(sin(pet.tailPhase)) * 2.4

            // Пышный лисий хвост с белым кончиком
            let tailPath = Path(ellipseIn: CGRect(x: -16.5, y: -14.2 + wag * 0.5, width: 10.5, height: 5.8))
            ctx.fill(tailPath, with: .color(rust))
            ctx.fill(Path(ellipseIn: CGRect(x: -17.2, y: -13.4 + wag * 0.5, width: 4.2, height: 4.2)), with: .color(snow))
            ctx.stroke(tailPath, with: .color(outline), lineWidth: 0.75)

            for (lx, swing) in [(-6.0, legSwing), (-3.0, -legSwing), (2.8, -legSwing), (5.5, legSwing)] {
                let p = Path(roundedRect: CGRect(x: lx + swing * 0.45 - 1.2, y: -5.0, width: 2.4, height: 5.0), cornerRadius: 1.0)
                ctx.fill(p, with: .color(darkBoot))
            }

            let body = Path(roundedRect: CGRect(x: -8.2, y: -12.2, width: 16.2, height: 8.0), cornerRadius: 4.0)
            ctx.fill(body, with: .color(rust))
            ctx.fill(Path(ellipseIn: CGRect(x: 2.5, y: -11.2, width: 5.6, height: 6.4)), with: .color(snow))
            ctx.stroke(body, with: .color(outline), lineWidth: 0.85)

            let headY: CGFloat = pet.state == .eating ? -15.2 : -17.8
            var ears = Path()
            ears.move(to: CGPoint(x: 3.0, y: headY + 1.5))
            ears.addLine(to: CGPoint(x: 2.0, y: headY - 4.5))
            ears.addLine(to: CGPoint(x: 6.2, y: headY + 0.5))
            ears.closeSubpath()
            ears.move(to: CGPoint(x: 7.4, y: headY + 0.5))
            ears.addLine(to: CGPoint(x: 10.8, y: headY - 4.5))
            ears.addLine(to: CGPoint(x: 11.2, y: headY + 1.8))
            ears.closeSubpath()
            ctx.fill(ears, with: .color(darkBoot))

            let head = Path(roundedRect: CGRect(x: 2.5, y: headY, width: 9.8, height: 8.4), cornerRadius: 4.0)
            ctx.fill(head, with: .color(rust))
            ctx.stroke(head, with: .color(outline), lineWidth: 0.8)

            var snout = Path()
            snout.move(to: CGPoint(x: 9.5, y: headY + 3.0))
            snout.addLine(to: CGPoint(x: 15.0, y: headY + 5.2))
            snout.addLine(to: CGPoint(x: 9.5, y: headY + 7.4))
            snout.closeSubpath()
            ctx.fill(snout, with: .color(snow))
            ctx.stroke(snout, with: .color(outline), lineWidth: 0.7)
            ctx.fill(Path(ellipseIn: CGRect(x: 13.8, y: headY + 4.4, width: 1.7, height: 1.6)), with: .color(.black))
            ctx.fill(Path(ellipseIn: CGRect(x: 8.5, y: headY + 2.5, width: 1.8, height: 1.8)), with: .color(.black))
        }
    }

    // MARK: 5. Robo-Dog (Cyber Titanium Quadruped with LED Visor & Agent Antenna)

    public static func drawRoboDog(in gc: inout GraphicsContext, pet: PetActor, scale: CGFloat) {
        gc.drawLayer { ctx in
            ctx.translateBy(x: pet.x, y: pet.y + pet.perchY + pet.jumpY + pet.danceBounce)
            ctx.scaleBy(x: (pet.facingRight ? 1 : -1) * scale, y: scale)

            let outline = Color.black.opacity(0.75)
            let metal = Color(red: 0.74, green: 0.78, blue: 0.84)
            let chassis = Color(red: 0.22, green: 0.25, blue: 0.30)
            let ledColor = pet.agentAlertGlow > 0
                ? Color(red: 1.0, green: 0.78, blue: 0.18)
                : Color(red: 0.22, green: 0.92, blue: 0.98)

            let isMoving = pet.state == .strolling || pet.state == .chasingBall || pet.state == .goingToBowl || pet.state == .goingHome
            let legSwing = isMoving ? CGFloat(sin(pet.walkPhase)) * 2.8 : 0

            for (lx, swing) in [(-6.2, legSwing), (-3.2, -legSwing), (3.0, -legSwing), (5.8, legSwing)] {
                let p = Path(roundedRect: CGRect(x: lx + swing * 0.45 - 1.2, y: -5.5, width: 2.4, height: 5.5), cornerRadius: 0.8)
                ctx.fill(p, with: .color(chassis))
                ctx.stroke(p, with: .color(outline), lineWidth: 0.6)
            }

            let body = Path(roundedRect: CGRect(x: -8.5, y: -12.4, width: 17.0, height: 7.6), cornerRadius: 2.4)
            ctx.fill(body, with: .color(metal))
            ctx.stroke(body, with: .color(outline), lineWidth: 0.85)

            // Светодиодная полоса на корпусе
            ctx.fill(Path(roundedRect: CGRect(x: -4.5, y: -9.2, width: 9.0, height: 1.6), cornerRadius: 0.8), with: .color(ledColor))

            let headY: CGFloat = pet.state == .eating ? -15.0 : -17.6
            // Антенна статуса ИИ-агентов
            var ant = Path()
            ant.move(to: CGPoint(x: 6.5, y: headY))
            ant.addLine(to: CGPoint(x: 5.5, y: headY - 4.2))
            ctx.stroke(ant, with: .color(chassis), lineWidth: 1.0)
            ctx.fill(Path(ellipseIn: CGRect(x: 4.3, y: headY - 6.0, width: 2.6, height: 2.6)), with: .color(ledColor))

            let head = Path(roundedRect: CGRect(x: 3.0, y: headY, width: 9.6, height: 7.4), cornerRadius: 2.2)
            ctx.fill(head, with: .color(metal))
            ctx.stroke(head, with: .color(outline), lineWidth: 0.85)

            // Визор-экран с LED-глазом
            let visor = Path(roundedRect: CGRect(x: 6.8, y: headY + 1.6, width: 5.2, height: 3.8), cornerRadius: 1.2)
            ctx.fill(visor, with: .color(chassis))
            ctx.fill(Path(ellipseIn: CGRect(x: 8.6, y: headY + 2.5, width: 2.2, height: 2.0)), with: .color(ledColor))
        }
    }
}
