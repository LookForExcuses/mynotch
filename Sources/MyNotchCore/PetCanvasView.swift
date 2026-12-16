import SwiftUI
import AppKit

/// Прозрачный холст вокруг динамического острова, рисующий питомцев, будку, когтеточку, миски с едой и мячик.
public struct PetOverlayView: View {
    @ObservedObject var m: Model

    public init(m: Model) {
        self.m = m
    }

    public var body: some View {
        if m.petSelection.isEnabled {
            TimelineView(.animation(minimumInterval: 1.0 / 30.0, paused: !m.petSelection.isEnabled)) { ctx in
                let t = ctx.date.timeIntervalSinceReferenceDate
                let snap = PetWorldService.shared.advanceAndRead(at: t)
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
                .allowsHitTesting(false)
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
                                Color(red: 0.11, green: 0.13, blue: 0.18),
                                Color(red: 0.06, green: 0.07, blue: 0.10),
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
                    Text("Питомцы выключены. Выберите собаку, кошку или обоих выше.")
                        .font(.footnote)
                        .foregroundColor(.white.opacity(0.65))
                } else {
                    Canvas { gc, sz in
                        // Мини-макет чёлки по центру верхней грани превью
                        let miniIslandW: CGFloat = 150
                        let miniIslandH: CGFloat = 28
                        let islandX = (sz.width - miniIslandW) / 2
                        let notchRect = CGRect(x: islandX, y: 0, width: miniIslandW, height: miniIslandH)
                        let notchPath = NotchShape(topRadius: 5, bottomRadius: 11).path(in: notchRect)
                        gc.fill(notchPath, with: .color(.black))
                        gc.stroke(notchPath, with: .color(.white.opacity(0.18)), lineWidth: 0.8)

                        // Тонкая линия меню-бара по бокам
                        var menuLine = Path()
                        menuLine.move(to: CGPoint(x: 0, y: miniIslandH))
                        menuLine.addLine(to: CGPoint(x: islandX, y: miniIslandH))
                        menuLine.move(to: CGPoint(x: islandX + miniIslandW, y: miniIslandH))
                        menuLine.addLine(to: CGPoint(x: sz.width, y: miniIslandH))
                        gc.stroke(menuLine, with: .color(.white.opacity(0.12)), lineWidth: 0.7)

                        let scale = CGFloat(m.petScale)
                        let sel = m.petSelection

                        if m.petPropsEnabled {
                            if sel.hasDog {
                                PetVectorRenderer.drawDoghouse(in: &gc, x: islandX - 96, groundY: miniIslandH, scale: scale)
                            }
                            if sel.hasCat {
                                PetVectorRenderer.drawCatScratchingPost(
                                    in: &gc,
                                    x: islandX + miniIslandW + 96,
                                    groundY: miniIslandH,
                                    pomAngle: sin(t * 3.4) * 0.35,
                                    scale: scale
                                )
                            }
                        }

                        if m.petFoodEnabled {
                            if sel.hasDog {
                                let bx = sel == .both ? (islandX - 54) : (islandX + miniIslandW + 58)
                                PetVectorRenderer.drawBowl(in: &gc, x: bx, groundY: miniIslandH, fill: 0.85, food: m.petFood, isCat: false, scale: scale)
                            }
                            if sel.hasCat {
                                let bx = sel == .both ? (islandX + miniIslandW + 54) : (islandX - 58)
                                PetVectorRenderer.drawBowl(in: &gc, x: bx, groundY: miniIslandH, fill: 0.85, food: m.petFood, isCat: true, scale: scale)
                            }
                        }

                        let floorY = miniIslandH + 34
                        let ballX = sz.width / 2 + CGFloat(sin(t * 1.9)) * 46
                        if m.petBallEnabled {
                            let bounce = abs(CGFloat(sin(t * 4.2))) * 7
                            PetVectorRenderer.drawBall(in: &gc, x: ballX, y: floorY - 5.2 - bounce, rotation: t * 3.0, scale: scale)
                        }

                        if sel.hasDog {
                            let dx = sz.width / 2 - 36 + CGFloat(sin(t * 1.4)) * 22
                            var demoDog = PetActor(species: .dog, x: dx, y: floorY, facingRight: cos(t * 1.4) >= 0)
                            demoDog.walkPhase = t * 8.0
                            demoDog.tailPhase = t * 11.0
                            PetVectorRenderer.drawDog(in: &gc, pet: demoDog, scale: scale)
                        }
                        if sel.hasCat {
                            let cx = sz.width / 2 + 38 - CGFloat(sin(t * 1.25)) * 22
                            var demoCat = PetActor(species: .cat, x: cx, y: floorY, facingRight: -cos(t * 1.25) >= 0)
                            demoCat.walkPhase = t * 7.5
                            demoCat.tailPhase = t * 5.0
                            PetVectorRenderer.drawCat(in: &gc, pet: demoCat, scale: scale)
                        }
                    }
                }
            }
            .frame(height: 82)
        }
    }
}

// MARK: - Crisp Retina Vector Renderer for Pets & Props

public enum PetVectorRenderer {
    public static func drawScene(
        in gc: inout GraphicsContext,
        snapshot: PetWorldSnapshot,
        geometry: PetPerimeterGeometry,
        config: PetWorldConfig
    ) {
        let scale = max(0.75, min(1.45, config.scale))
        let sel = config.selection

        // 1. Будка собаки и когтеточка кота
        if config.propsEnabled {
            if sel.hasDog {
                let hx = geometry.dogHomeX(selection: sel)
                drawDoghouse(in: &gc, x: hx, groundY: geometry.groundY(at: hx), scale: scale)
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
        }

        // 2. Миски с выбранной едой
        if config.foodEnabled {
            if sel.hasDog {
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
            if sel.hasCat {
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

        // 3. Питомцы (собака и/или кошка)
        for pet in snapshot.pets {
            switch pet.species {
            case .dog:
                drawDog(in: &gc, pet: pet, scale: scale)
            case .cat:
                drawCat(in: &gc, pet: pet, scale: scale)
            }
        }

        // 4. Мячик
        if config.ballEnabled {
            drawBall(
                in: &gc,
                x: snapshot.ball.x,
                y: snapshot.ball.y,
                rotation: snapshot.ball.rotation,
                scale: scale
            )
        }

        // 5. Плавающие частицы (zZz, сердечки сытости, искры)
        for p in snapshot.particles {
            let alpha = max(0, 1.0 - p.age / max(0.1, p.life))
            let color: Color = p.text == "♥" ? Color(red: 1.0, green: 0.38, blue: 0.48) : .white
            let txt = Text(p.text)
                .font(.system(size: 9.5 * scale, weight: .bold, design: .rounded))
                .foregroundColor(color.opacity(alpha))
            gc.draw(txt, at: CGPoint(x: p.x, y: p.y))
        }
    }

    // MARK: Props: Doghouse, Cat Scratching Post, Food Bowl, Ball

    public static func drawDoghouse(in gc: inout GraphicsContext, x: CGFloat, groundY: CGFloat, scale: CGFloat) {
        gc.drawLayer { ctx in
            ctx.translateBy(x: x, y: groundY)
            ctx.scaleBy(x: scale, y: scale)

            let outline = Color.black.opacity(0.60)
            let wood = Color(red: 0.80, green: 0.56, blue: 0.34)
            let roofColor = Color(red: 0.76, green: 0.24, blue: 0.22)
            let doorDark = Color(red: 0.12, green: 0.09, blue: 0.08)

            // Тень на опоре
            ctx.fill(Path(ellipseIn: CGRect(x: -13, y: -2, width: 26, height: 3.5)), with: .color(.black.opacity(0.28)))

            // Стены будки
            let wallRect = CGRect(x: -10.5, y: -14.5, width: 21, height: 14.5)
            let wallPath = Path(roundedRect: wallRect, cornerRadius: 2.0)
            ctx.fill(wallPath, with: .color(wood))
            ctx.stroke(wallPath, with: .color(outline), lineWidth: 0.9)

            // Арочный вход
            var door = Path()
            door.move(to: CGPoint(x: -4.5, y: 0))
            door.addLine(to: CGPoint(x: -4.5, y: -6.5))
            door.addArc(center: CGPoint(x: 0, y: -6.5), radius: 4.5, startAngle: .degrees(180), endAngle: .degrees(0), clockwise: false)
            door.addLine(to: CGPoint(x: 4.5, y: 0))
            door.closeSubpath()
            ctx.fill(door, with: .color(doorDark))

            // Двускатная крыша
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

            // Маленькая белая косточка над входом
            let boneBar = Path(roundedRect: CGRect(x: -3.2, y: -14.2, width: 6.4, height: 1.8), cornerRadius: 0.9)
            ctx.fill(boneBar, with: .color(.white.opacity(0.92)))
            ctx.fill(Path(ellipseIn: CGRect(x: -4.3, y: -14.8, width: 2.2, height: 2.8)), with: .color(.white.opacity(0.92)))
            ctx.fill(Path(ellipseIn: CGRect(x: 2.1, y: -14.8, width: 2.2, height: 2.8)), with: .color(.white.opacity(0.92)))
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

            // Основание когтеточки
            let basePath = Path(roundedRect: CGRect(x: -11, y: -3.2, width: 22, height: 3.2), cornerRadius: 1.6)
            ctx.fill(basePath, with: .color(plush))
            ctx.stroke(basePath, with: .color(outline), lineWidth: 0.8)

            // Сизалевый столбик
            let postRect = CGRect(x: -3.0, y: -19.5, width: 6.0, height: 16.5)
            let postPath = Path(roundedRect: postRect, cornerRadius: 1.2)
            ctx.fill(postPath, with: .color(sisal))
            ctx.stroke(postPath, with: .color(outline), lineWidth: 0.8)

            // Витки сизалевой верёвки
            for yOff in stride(from: -17.0, through: -5.0, by: 3.0) {
                var rope = Path()
                rope.move(to: CGPoint(x: -2.8, y: yOff))
                rope.addLine(to: CGPoint(x: 2.8, y: yOff + 1.2))
                ctx.stroke(rope, with: .color(Color(red: 0.60, green: 0.46, blue: 0.26)), lineWidth: 0.75)
            }

            // Верхняя мягкая лежанка для кота
            let perchPath = Path(roundedRect: CGRect(x: -9.5, y: -22.5, width: 19, height: 3.4), cornerRadius: 1.7)
            ctx.fill(perchPath, with: .color(plush))
            ctx.stroke(perchPath, with: .color(outline), lineWidth: 0.8)

            // Дужка и висящий на ниточке помпон-мячик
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

            // Еда внутри миски (зависит от выбранного вида еды и остатка)
            if fill > 0.08 {
                let h = CGFloat(min(1.0, fill)) * 3.8
                switch food {
                case .kibble:
                    let mound = Path(ellipseIn: CGRect(x: -5.4, y: -3.8 - h * 0.7, width: 10.8, height: h + 2.4))
                    ctx.fill(mound, with: .color(food.fillColor))
                    for dx: CGFloat in [-3.0, -0.8, 1.4, 3.1] {
                        ctx.fill(Path(ellipseIn: CGRect(x: dx - 1.1, y: -4.2 - h * 0.5, width: 2.2, height: 1.7)), with: .color(Color(red: 0.46, green: 0.27, blue: 0.11)))
                    }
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

            // Трапециевидная миска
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

    public static func drawBall(
        in gc: inout GraphicsContext,
        x: CGFloat,
        y: CGFloat,
        rotation: Double,
        scale: CGFloat
    ) {
        gc.drawLayer { ctx in
            ctx.translateBy(x: x, y: y)
            ctx.scaleBy(x: scale, y: scale)
            ctx.rotate(by: .radians(rotation))

            let r: CGFloat = 5.0
            let circle = Path(ellipseIn: CGRect(x: -r, y: -r, width: r * 2, height: r * 2))
            ctx.fill(circle, with: .color(Color(red: 1.0, green: 0.80, blue: 0.18)))

            // Яркая полоска на мячике, чтобы было видно вращение при качении
            var stripe = Path()
            stripe.move(to: CGPoint(x: -r + 0.8, y: 0))
            stripe.addQuadCurve(to: CGPoint(x: r - 0.8, y: 0), control: CGPoint(x: 0, y: -3.0))
            ctx.stroke(stripe, with: .color(Color(red: 0.95, green: 0.26, blue: 0.32)), lineWidth: 1.8)

            ctx.stroke(circle, with: .color(.black.opacity(0.55)), lineWidth: 0.8)
        }
    }

    // MARK: Pets: Golden Corgi Dog & Tuxedo Cat

    public static func drawDog(in gc: inout GraphicsContext, pet: PetActor, scale: CGFloat) {
        gc.drawLayer { ctx in
            ctx.translateBy(x: pet.x, y: pet.y + pet.perchY + pet.jumpY)
            ctx.scaleBy(x: (pet.facingRight ? 1 : -1) * scale, y: scale)

            let outline = Color.black.opacity(0.62)
            let coat = Color(red: 0.92, green: 0.56, blue: 0.23)
            let cream = Color(red: 0.99, green: 0.96, blue: 0.90)

            // Тень под лапками
            ctx.fill(Path(ellipseIn: CGRect(x: -10, y: -1.8, width: 20, height: 3.0)), with: .color(.black.opacity(0.26)))

            if pet.state == .restingAtHome {
                // Свернулся калачиком у будки
                let body = Path(roundedRect: CGRect(x: -9.5, y: -9.0, width: 19, height: 9.0), cornerRadius: 4.5)
                ctx.fill(body, with: .color(coat))
                ctx.stroke(body, with: .color(outline), lineWidth: 0.85)

                let head = Path(ellipseIn: CGRect(x: 2.0, y: -11.5, width: 9.5, height: 8.5))
                ctx.fill(head, with: .color(coat))
                ctx.stroke(head, with: .color(outline), lineWidth: 0.8)

                // Закрытый спящий глазик
                var sleepEye = Path()
                sleepEye.move(to: CGPoint(x: 6.2, y: -7.2))
                sleepEye.addQuadCurve(to: CGPoint(x: 9.0, y: -7.2), control: CGPoint(x: 7.6, y: -5.8))
                ctx.stroke(sleepEye, with: .color(.black.opacity(0.8)), lineWidth: 0.9)
                return
            }

            let isMoving = pet.state == .strolling || pet.state == .chasingBall || pet.state == .goingToBowl || pet.state == .goingHome
            let legSwing = isMoving ? CGFloat(sin(pet.walkPhase)) * 2.8 : 0
            let bodyBounce = isMoving ? abs(CGFloat(cos(pet.walkPhase))) * 1.1 : 0
            let eatDip = pet.state == .eating ? (2.8 + CGFloat(abs(sin(pet.headBob))) * 2.2) : 0

            // Виляющий пушистый хвостик
            let wag = CGFloat(sin(pet.tailPhase)) * 2.6
            var tail = Path()
            tail.move(to: CGPoint(x: -8.5, y: -9.5 - bodyBounce))
            tail.addQuadCurve(
                to: CGPoint(x: -13.5, y: -15.0 + wag - bodyBounce),
                control: CGPoint(x: -13.0, y: -10.5 - bodyBounce)
            )
            ctx.stroke(tail, with: .color(coat), style: StrokeStyle(lineWidth: 3.4, lineCap: .round))
            ctx.stroke(tail, with: .color(cream), style: StrokeStyle(lineWidth: 1.4, lineCap: .round))

            // Четыре белые лапки
            let legOffsets: [(CGFloat, CGFloat)] = [
                (-6.5, legSwing),
                (-3.5, -legSwing),
                (3.2, -legSwing),
                (6.0, legSwing),
            ]
            for (lx, swing) in legOffsets {
                let legRect = CGRect(x: lx + swing * 0.45 - 1.4, y: -5.2, width: 2.8, height: 5.2)
                let legPath = Path(roundedRect: legRect, cornerRadius: 1.2)
                ctx.fill(legPath, with: .color(cream))
                ctx.stroke(legPath, with: .color(outline), lineWidth: 0.7)
            }

            // Туловище корги с белой грудкой
            let bodyRect = CGRect(x: -9.0, y: -12.6 - bodyBounce, width: 17.5, height: 8.6)
            let bodyPath = Path(roundedRect: bodyRect, cornerRadius: 4.2)
            ctx.fill(bodyPath, with: .color(coat))

            let chestPath = Path(ellipseIn: CGRect(x: 2.2, y: -11.5 - bodyBounce, width: 6.8, height: 7.2))
            ctx.fill(chestPath, with: .color(cream))
            ctx.stroke(bodyPath, with: .color(outline), lineWidth: 0.85)

            // Голова и мордочка
            let headY = -18.2 - bodyBounce + eatDip
            let headRect = CGRect(x: 2.5, y: headY, width: 10.2, height: 9.2)
            let headPath = Path(roundedRect: headRect, cornerRadius: 4.3)

            // Ушки корги
            var leftEar = Path()
            leftEar.move(to: CGPoint(x: 3.6, y: headY + 1.5))
            leftEar.addLine(to: CGPoint(x: 2.2, y: headY - 4.2))
            leftEar.addLine(to: CGPoint(x: 6.4, y: headY + 0.5))
            leftEar.closeSubpath()

            var rightEar = Path()
            rightEar.move(to: CGPoint(x: 7.6, y: headY + 0.6))
            rightEar.addLine(to: CGPoint(x: 10.2, y: headY - 4.0))
            rightEar.addLine(to: CGPoint(x: 11.4, y: headY + 1.8))
            rightEar.closeSubpath()

            ctx.fill(leftEar, with: .color(coat))
            ctx.stroke(leftEar, with: .color(outline), lineWidth: 0.75)
            ctx.fill(rightEar, with: .color(coat))
            ctx.stroke(rightEar, with: .color(outline), lineWidth: 0.75)

            ctx.fill(headPath, with: .color(coat))
            ctx.stroke(headPath, with: .color(outline), lineWidth: 0.85)

            // Белая мордочка и чёрный носик
            let muzzle = Path(roundedRect: CGRect(x: 9.4, y: headY + 3.6, width: 5.0, height: 4.0), cornerRadius: 1.8)
            ctx.fill(muzzle, with: .color(cream))
            ctx.stroke(muzzle, with: .color(outline), lineWidth: 0.7)
            ctx.fill(Path(ellipseIn: CGRect(x: 12.8, y: headY + 3.9, width: 2.0, height: 1.7)), with: .color(.black))

            // Глазик
            ctx.fill(Path(ellipseIn: CGRect(x: 8.6, y: headY + 2.5, width: 1.9, height: 1.9)), with: .color(.black))
        }
    }

    public static func drawCat(in gc: inout GraphicsContext, pet: PetActor, scale: CGFloat) {
        gc.drawLayer { ctx in
            ctx.translateBy(x: pet.x, y: pet.y + pet.perchY + pet.jumpY)
            ctx.scaleBy(x: (pet.facingRight ? 1 : -1) * scale, y: scale)

            let outline = Color.black.opacity(0.65)
            let fur = Color(red: 0.24, green: 0.27, blue: 0.34)
            let whiteBib = Color(red: 0.97, green: 0.97, blue: 0.99)
            let pinkEar = Color(red: 0.96, green: 0.56, blue: 0.64)
            let greenEye = Color(red: 0.35, green: 0.92, blue: 0.58)

            // Тень
            ctx.fill(Path(ellipseIn: CGRect(x: -9, y: -1.6, width: 18, height: 2.8)), with: .color(.black.opacity(0.24)))

            // 1. Кот свернулся клубочком (на верхней лежанке когтеточки)
            if pet.state == .restingAtHome {
                let loaf = Path(roundedRect: CGRect(x: -8.5, y: -8.2, width: 17.0, height: 8.2), cornerRadius: 4.1)
                ctx.fill(loaf, with: .color(fur))
                ctx.stroke(loaf, with: .color(outline), lineWidth: 0.85)

                var ear = Path()
                ear.move(to: CGPoint(x: 3.0, y: -7.5))
                ear.addLine(to: CGPoint(x: 5.0, y: -11.2))
                ear.addLine(to: CGPoint(x: 7.2, y: -7.2))
                ear.closeSubpath()
                ctx.fill(ear, with: .color(fur))
                ctx.stroke(ear, with: .color(outline), lineWidth: 0.7)
                return
            }

            // 2. Кот встал на задние лапки и точит когти о столбик когтеточки!
            if pet.state == .scratchingPost {
                var tail = Path()
                tail.move(to: CGPoint(x: -4.5, y: -3.5))
                tail.addQuadCurve(
                    to: CGPoint(x: -11.5, y: -9.0 + CGFloat(sin(pet.tailPhase)) * 2.5),
                    control: CGPoint(x: -10.0, y: -3.0)
                )
                ctx.stroke(tail, with: .color(fur), style: StrokeStyle(lineWidth: 2.4, lineCap: .round))

                // Вытянутое вертикально тельце
                let body = Path(roundedRect: CGRect(x: -5.0, y: -16.5, width: 8.5, height: 14.0), cornerRadius: 4.0)
                ctx.fill(body, with: .color(fur))
                ctx.stroke(body, with: .color(outline), lineWidth: 0.85)

                // Задние белые носочки на полу
                ctx.fill(Path(roundedRect: CGRect(x: -3.8, y: -3.2, width: 3.4, height: 3.2), cornerRadius: 1.2), with: .color(whiteBib))
                ctx.fill(Path(roundedRect: CGRect(x: 0.2, y: -3.2, width: 3.4, height: 3.2), cornerRadius: 1.2), with: .color(whiteBib))

                // Передние лапки перебирают вверх-вниз по сизалевому столбику
                let paw1Y = -14.5 + CGFloat(sin(pet.scratchPhase)) * 2.6
                let paw2Y = -14.5 - CGFloat(sin(pet.scratchPhase)) * 2.6
                let paw1 = Path(roundedRect: CGRect(x: 2.2, y: paw1Y, width: 6.2, height: 2.4), cornerRadius: 1.2)
                let paw2 = Path(roundedRect: CGRect(x: 2.2, y: paw2Y, width: 6.2, height: 2.4), cornerRadius: 1.2)
                ctx.fill(paw1, with: .color(whiteBib))
                ctx.stroke(paw1, with: .color(outline), lineWidth: 0.65)
                ctx.fill(paw2, with: .color(whiteBib))
                ctx.stroke(paw2, with: .color(outline), lineWidth: 0.65)

                // Голова с острыми ушками, смотрит вверх на помпон
                let headRect = CGRect(x: -4.2, y: -23.0, width: 8.8, height: 7.8)
                var ears = Path()
                ears.move(to: CGPoint(x: -3.6, y: -21.5))
                ears.addLine(to: CGPoint(x: -4.4, y: -26.2))
                ears.addLine(to: CGPoint(x: -0.6, y: -22.5))
                ears.move(to: CGPoint(x: 0.8, y: -22.5))
                ears.addLine(to: CGPoint(x: 4.2, y: -26.2))
                ears.addLine(to: CGPoint(x: 4.2, y: -21.5))
                ctx.fill(ears, with: .color(fur))
                ctx.stroke(ears, with: .color(outline), lineWidth: 0.75)

                let headPath = Path(roundedRect: headRect, cornerRadius: 3.8)
                ctx.fill(headPath, with: .color(fur))
                ctx.stroke(headPath, with: .color(outline), lineWidth: 0.8)
                ctx.fill(Path(ellipseIn: CGRect(x: 1.4, y: -20.5, width: 1.8, height: 1.8)), with: .color(greenEye))
                return
            }

            // 3. Обычная ходьба, бег за мячиком, сидение или еда у миски
            let isMoving = pet.state == .strolling || pet.state == .chasingBall || pet.state == .goingToBowl || pet.state == .goingHome
            let legSwing = isMoving ? CGFloat(sin(pet.walkPhase)) * 2.6 : 0
            let bodyBounce = isMoving ? abs(CGFloat(cos(pet.walkPhase))) * 0.9 : 0
            let eatDip = pet.state == .eating ? (2.6 + CGFloat(abs(sin(pet.headBob))) * 2.0) : 0

            // Изогнутый кошачий хвост трубой
            let sway = CGFloat(sin(pet.tailPhase)) * 2.8
            var tail = Path()
            tail.move(to: CGPoint(x: -7.8, y: -10.2 - bodyBounce))
            tail.addCurve(
                to: CGPoint(x: -11.5 + sway * 0.5, y: -19.5 - bodyBounce),
                control1: CGPoint(x: -13.0, y: -11.5 - bodyBounce),
                control2: CGPoint(x: -14.0, y: -17.0 - bodyBounce)
            )
            ctx.stroke(tail, with: .color(fur), style: StrokeStyle(lineWidth: 2.5, lineCap: .round))

            // Лапки в белых «носочках»
            let legs: [(CGFloat, CGFloat)] = [(-5.8, legSwing), (-3.0, -legSwing), (2.6, -legSwing), (5.2, legSwing)]
            for (lx, swing) in legs {
                let r = CGRect(x: lx + swing * 0.45 - 1.2, y: -5.2, width: 2.4, height: 5.2)
                let p = Path(roundedRect: r, cornerRadius: 1.1)
                ctx.fill(p, with: .color(whiteBib))
                ctx.stroke(p, with: .color(outline), lineWidth: 0.65)
            }

            // Гибкое кошачье тело с белой манишкой
            let bodyRect = CGRect(x: -8.0, y: -12.4 - bodyBounce, width: 15.6, height: 8.0)
            let bodyPath = Path(roundedRect: bodyRect, cornerRadius: 4.0)
            ctx.fill(bodyPath, with: .color(fur))
            ctx.fill(Path(ellipseIn: CGRect(x: 2.2, y: -11.2 - bodyBounce, width: 5.4, height: 6.2)), with: .color(whiteBib))
            ctx.stroke(bodyPath, with: .color(outline), lineWidth: 0.85)

            // Голова и острые треугольные ушки
            let headY = -18.0 - bodyBounce + eatDip
            var leftEar = Path()
            leftEar.move(to: CGPoint(x: 3.0, y: headY + 1.8))
            leftEar.addLine(to: CGPoint(x: 2.6, y: headY - 3.8))
            leftEar.addLine(to: CGPoint(x: 6.4, y: headY + 0.6))
            leftEar.closeSubpath()

            var rightEar = Path()
            rightEar.move(to: CGPoint(x: 7.2, y: headY + 0.6))
            rightEar.addLine(to: CGPoint(x: 10.6, y: headY - 3.8))
            rightEar.addLine(to: CGPoint(x: 11.0, y: headY + 2.0))
            rightEar.closeSubpath()

            ctx.fill(leftEar, with: .color(fur))
            ctx.stroke(leftEar, with: .color(outline), lineWidth: 0.75)
            ctx.fill(rightEar, with: .color(fur))
            ctx.stroke(rightEar, with: .color(outline), lineWidth: 0.75)

            var innerEar = Path()
            innerEar.move(to: CGPoint(x: 8.1, y: headY + 0.6))
            innerEar.addLine(to: CGPoint(x: 10.1, y: headY - 2.3))
            innerEar.addLine(to: CGPoint(x: 10.3, y: headY + 1.2))
            innerEar.closeSubpath()
            ctx.fill(innerEar, with: .color(pinkEar))

            let headRect = CGRect(x: 2.4, y: headY, width: 9.4, height: 8.4)
            let headPath = Path(roundedRect: headRect, cornerRadius: 4.1)
            ctx.fill(headPath, with: .color(fur))
            ctx.stroke(headPath, with: .color(outline), lineWidth: 0.85)

            // Белые щёчки, розовый носик и зелёный кошачий глаз
            ctx.fill(Path(ellipseIn: CGRect(x: 8.8, y: headY + 4.2, width: 3.6, height: 2.8)), with: .color(whiteBib))
            ctx.fill(Path(ellipseIn: CGRect(x: 11.0, y: headY + 4.1, width: 1.5, height: 1.3)), with: .color(pinkEar))
            ctx.fill(Path(ellipseIn: CGRect(x: 8.2, y: headY + 2.4, width: 1.9, height: 1.9)), with: .color(greenEye))
        }
    }
}
