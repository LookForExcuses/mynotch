import Foundation
import CoreGraphics

public enum PetBehaviorState: String, Equatable {
    case strolling
    case sitting
    case chasingBall
    case goingToBowl
    case eating
    case goingHome
    case restingAtHome
    case scratchingPost
    case beingPetted
    case flying

    public func label(for species: PetSpecies) -> String {
        switch self {
        case .strolling: return "Гуляет вокруг острова"
        case .sitting: return "Сидит и наблюдает"
        case .chasingBall: return "Гоняет мячик"
        case .goingToBowl: return "Бежит к миске"
        case .eating: return "Кушает из миски"
        case .goingHome:
            if species == .cat { return "Идёт к когтеточке" }
            if species == .parrot { return "Летит на жёрдочку" }
            return "Идёт к будке"
        case .restingAtHome:
            if species == .cat { return "Дремлет на когтеточке" }
            if species == .parrot { return "Сидит на жёрдочке" }
            return "Дремлет у будки"
        case .scratchingPost: return "Точит когти и бьёт помпон"
        case .beingPetted: return "Радуется поглаживанию ♥"
        case .flying: return "Перелетает над островом"
        }
    }
}

public struct PetWorldConfig: Equatable {
    public var selection: PetSelection
    public var foodEnabled: Bool
    public var foodKind: PetFoodKind
    public var ballEnabled: Bool
    public var propsEnabled: Bool
    public var pace: PetActivityPace
    public var scale: CGFloat
    public var nightLanternOn: Bool
    public var musicPlaying: Bool

    public init(
        selection: PetSelection = .both,
        foodEnabled: Bool = true,
        foodKind: PetFoodKind = .kibble,
        ballEnabled: Bool = true,
        propsEnabled: Bool = true,
        pace: PetActivityPace = .normal,
        scale: CGFloat = 1.0,
        nightLanternOn: Bool = false,
        musicPlaying: Bool = false
    ) {
        self.selection = selection
        self.foodEnabled = foodEnabled
        self.foodKind = foodKind
        self.ballEnabled = ballEnabled
        self.propsEnabled = propsEnabled
        self.pace = pace
        self.scale = scale
        self.nightLanternOn = nightLanternOn
        self.musicPlaying = musicPlaying
    }
}

public struct PetPerimeterGeometry: Equatable {
    public static let shoulderWidth: CGFloat = 152
    public static let bottomMargin: CGFloat = 44

    public let islandWidth: CGFloat
    public let islandHeight: CGFloat
    public let notchHeight: CGFloat
    public let canvasWidthOverride: CGFloat?
    public let canvasHeightOverride: CGFloat?

    public init(
        islandWidth: CGFloat,
        islandHeight: CGFloat,
        notchHeight: CGFloat,
        canvasWidthOverride: CGFloat? = nil,
        canvasHeightOverride: CGFloat? = nil
    ) {
        self.islandWidth = max(120, islandWidth)
        self.islandHeight = max(28, islandHeight)
        self.notchHeight = max(28, notchHeight)
        self.canvasWidthOverride = canvasWidthOverride
        self.canvasHeightOverride = canvasHeightOverride
    }

    /// Высота верхнего холста питомцев в свёрнутом режиме и на плечах строки меню: строго < 60 pt,
    /// чтобы погодные оверлеи (Snowtop `height > 60`) никогда не вырезали снег под свёрнутым островом.
    public static func snowSafeShoulderCanvasHeight(notchHeight: CGFloat) -> CGFloat {
        min(59, max(54, ceil(max(28, notchHeight) + 21)))
    }

    public var canvasWidth: CGFloat { max(islandWidth + 2 * Self.shoulderWidth, canvasWidthOverride ?? 0) }
    public var canvasHeight: CGFloat {
        if let overrideH = canvasHeightOverride, overrideH > 0 {
            return max(notchHeight + 14, overrideH)
        }
        return islandHeight + Self.bottomMargin
    }

    public var islandLeft: CGFloat { (canvasWidth - islandWidth) / 2 }
    public var islandRight: CGFloat { islandLeft + islandWidth }

    public var minWalkX: CGFloat { max(22, islandLeft - Self.shoulderWidth + 22) }
    public var maxWalkX: CGFloat { min(canvasWidth - 22, islandRight + Self.shoulderWidth - 22) }

    public func groundY(at x: CGFloat) -> CGFloat {
        let shoulderY = notchHeight
        let underY = min(canvasHeight - 3.0, islandHeight + 24)
        let rampOut: CGFloat = 18
        let rampIn: CGFloat = 6

        if x <= islandLeft - rampOut || x >= islandRight + rampOut {
            return shoulderY
        }
        if x >= islandLeft + rampIn && x <= islandRight - rampIn {
            return underY
        }
        if x < islandLeft + rampIn {
            let u = (x - (islandLeft - rampOut)) / (rampOut + rampIn)
            let s = 0.5 - 0.5 * cos(Double(max(0, min(1, u))) * .pi)
            return shoulderY + CGFloat(s) * (underY - shoulderY)
        } else {
            let u = (x - (islandRight - rampIn)) / (rampOut + rampIn)
            let s = 0.5 - 0.5 * cos(Double(max(0, u > 1 ? 1 : u)) * .pi)
            return underY + CGFloat(s) * (shoulderY - underY)
        }
    }

    public func dogHomeX(selection: PetSelection) -> CGFloat {
        (selection.hasCat || selection.hasParrot) ? (islandLeft - 116) : (islandLeft - 96)
    }

    public func catHomeX(selection: PetSelection) -> CGFloat {
        selection.hasDoghouse ? (islandRight + 116) : (islandRight + 96)
    }

    public var parrotPerchX: CGFloat {
        islandRight + 32
    }

    public func bowlX(for species: PetSpecies, selection: PetSelection) -> CGFloat {
        switch species {
        case .cat, .parrot:
            return selection.hasDoghouse ? (islandRight + 68) : (islandLeft - 78)
        case .dog, .fox, .robodog:
            return (selection.hasCat || selection.hasParrot) ? (islandLeft - 68) : (islandRight + 78)
        }
    }
}

public struct PetActor: Equatable, Identifiable {
    public var id: String { species.rawValue }
    public let species: PetSpecies
    public var x: CGFloat
    public var y: CGFloat
    public var facingRight: Bool
    public var walkPhase: Double = 0
    public var tailPhase: Double = 0
    public var headBob: Double = 0
    public var scratchPhase: Double = 0
    public var wingFlapPhase: Double = 0
    public var danceBounce: CGFloat = 0
    public var jumpY: CGFloat = 0
    public var perchY: CGFloat = 0

    public var state: PetBehaviorState = .strolling
    public var targetX: CGFloat
    public var flightStartX: CGFloat = 0
    public var stateTimer: Double = 0
    public var kicksRemaining: Int = 0
    public var hunger: Double
    public var energy: Double
    public var agentAlertGlow: Double = 0

    public init(species: PetSpecies, x: CGFloat, y: CGFloat, facingRight: Bool, hunger: Double = 28, energy: Double = 85) {
        self.species = species
        self.x = x
        self.y = y
        self.facingRight = facingRight
        self.targetX = x
        self.flightStartX = x
        self.hunger = hunger
        self.energy = energy
    }
}

public struct PetBall: Equatable {
    public var x: CGFloat
    public var y: CGFloat
    public var vx: CGFloat = 0
    public var vy: CGFloat = 0
    public var rotation: Double = 0
    public var isGrabbedByMouse: Bool = false
    public let radius: CGFloat = 5.4

    public init(x: CGFloat, y: CGFloat) {
        self.x = x
        self.y = y
    }
}

public struct PetParticle: Equatable, Identifiable {
    public let id = UUID()
    public var x: CGFloat
    public var y: CGFloat
    public var vy: CGFloat
    public var text: String
    public var age: Double = 0
    public var life: Double = 1.5
}

public struct PetWorldSnapshot: Equatable {
    public var pets: [PetActor] = []
    public var ball: PetBall = PetBall(x: 240, y: 56)
    public var dogBowlFill: Double = 1.0
    public var catBowlFill: Double = 1.0
    public var pomPomAngle: Double = 0.0
    public var particles: [PetParticle] = []

    public init() {}
}

public final class PetWorldService: ObservableObject {
    public static let shared = PetWorldService()

    @Published public private(set) var uiStatusSummary: [PetActor] = []

    private let lock = NSLock()
    private var snapshot = PetWorldSnapshot()
    private var pomPomVelocity: Double = 0
    private var bowlRefillTimer: Double = 0
    private var musicNoteCooldown: Double = 0
    private var lastStepTime: TimeInterval = 0
    private var lastSummaryPublish: TimeInterval = 0
    private var lastDragPoint: CGPoint = .zero
    private var lastDragTimestamp: TimeInterval = 0
    private var rngState: UInt64 = 0x5EED_CAFE_1234_9876

    public var currentGeometry = PetPerimeterGeometry(islandWidth: 200, islandHeight: 32, notchHeight: 32)
    public var currentConfig = PetWorldConfig()

    public init() {
        resetWorld(geometry: currentGeometry, config: currentConfig)
    }

    private func nextUnitRandom() -> Double {
        rngState ^= rngState >> 12
        rngState ^= rngState << 25
        rngState ^= rngState >> 27
        let val = rngState &* 2685821657736338717
        return Double(val % 10_000) / 10_000.0
    }

    private func randomRange(_ lo: CGFloat, _ hi: CGFloat) -> CGFloat {
        lo + CGFloat(nextUnitRandom()) * (hi - lo)
    }

    public func syncConfiguration(geometry: PetPerimeterGeometry, config: PetWorldConfig) {
        lock.lock()
        let prevSel = currentConfig.selection
        let prevHeight = currentGeometry.islandHeight
        currentGeometry = geometry
        currentConfig = config

        let desiredSpecies = config.selection.activeSpecies
        if desiredSpecies.isEmpty {
            snapshot.pets = []
            snapshot.particles = []
            lock.unlock()
            DispatchQueue.main.async { self.uiStatusSummary = [] }
            return
        }

        var updatedPets: [PetActor] = []
        for (idx, sp) in desiredSpecies.enumerated() {
            if var existing = snapshot.pets.first(where: { $0.species == sp }) {
                existing.x = min(geometry.maxWalkX, max(geometry.minWalkX, existing.x))
                if existing.state != .flying {
                    existing.y = geometry.groundY(at: existing.x)
                }
                updatedPets.append(existing)
            } else {
                let isLeftSpawn = (idx % 2 == 0)
                let offset = CGFloat(42 + idx * 18)
                let startX = isLeftSpawn
                    ? max(geometry.minWalkX + 10, geometry.islandLeft - offset)
                    : min(geometry.maxWalkX - 10, geometry.islandRight + offset)
                var actor = PetActor(
                    species: sp,
                    x: startX,
                    y: geometry.groundY(at: startX),
                    facingRight: isLeftSpawn,
                    hunger: Double(22 + (idx * 11) % 35),
                    energy: Double(88 - (idx * 7) % 25)
                )
                actor.targetX = geometry.islandLeft + geometry.islandWidth * CGFloat(0.25 + 0.15 * Double(idx % 4))
                updatedPets.append(actor)
            }
        }
        snapshot.pets = updatedPets

        if prevSel != config.selection || snapshot.ball.x < geometry.minWalkX || snapshot.ball.x > geometry.maxWalkX {
            let bx = geometry.islandLeft + geometry.islandWidth * 0.5
            snapshot.ball = PetBall(x: bx, y: geometry.groundY(at: bx) - 5.4)
        } else if !snapshot.ball.isGrabbedByMouse {
            let targetFloorY = geometry.groundY(at: snapshot.ball.x) - snapshot.ball.radius
            if geometry.islandHeight > prevHeight + 1.0 && snapshot.ball.y < targetFloorY {
                snapshot.ball.y = targetFloorY
            } else if geometry.islandHeight < prevHeight - 1.0 && snapshot.ball.y > targetFloorY + 8 {
                snapshot.ball.y = targetFloorY
            }
        }
        let summaryCopy = snapshot.pets
        lock.unlock()

        DispatchQueue.main.async { self.uiStatusSummary = summaryCopy }
    }

    public func resetWorld(geometry: PetPerimeterGeometry, config: PetWorldConfig) {
        lock.lock()
        snapshot = PetWorldSnapshot()
        currentGeometry = geometry
        currentConfig = config
        lock.unlock()
        syncConfiguration(geometry: geometry, config: config)
    }

    // MARK: - Interactive Mouse Hit-Testing, Petting & Ball Fling

    /// Возвращает true, если пользователь сейчас удерживает мячик зажатой кнопкой мыши.
    public var isBallGrabbed: Bool {
        lock.lock()
        defer { lock.unlock() }
        return snapshot.ball.isGrabbedByMouse
    }

    /// Проверяет, находится ли курсор (в координатах холста сверху вниз) прямо над питомцем или мячиком.
    public func isInteractiveTarget(at point: CGPoint) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        guard currentConfig.selection.isEnabled else { return false }

        if currentConfig.ballEnabled {
            let dx = point.x - snapshot.ball.x
            let dy = point.y - snapshot.ball.y
            if hypot(dx, dy) <= 16 { return true }
        }
        let hitRadius = 18 * max(1.0, currentConfig.scale)
        for p in snapshot.pets {
            let centerY = p.y + p.perchY + p.jumpY - 9 * currentConfig.scale
            if hypot(point.x - p.x, point.y - centerY) <= hitRadius {
                return true
            }
        }
        return false
    }

    /// Погладить питомца под курсором (вызывает радость, мурчание/виляние хвостом и сердечки).
    @discardableResult
    public func petAnimal(at point: CGPoint) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        let hitRadius = 20 * max(1.0, currentConfig.scale)
        var hitAny = false
        for i in snapshot.pets.indices {
            let p = snapshot.pets[i]
            let centerY = p.y + p.perchY + p.jumpY - 9 * currentConfig.scale
            if hypot(point.x - p.x, point.y - centerY) <= hitRadius {
                snapshot.pets[i].state = .beingPetted
                snapshot.pets[i].stateTimer = 2.4
                snapshot.pets[i].jumpY = -4.5
                snapshot.pets[i].energy = min(100, snapshot.pets[i].energy + 8)
                spawnParticle(x: p.x, y: centerY - 10, text: "♥", life: 1.3)
                hitAny = true
            }
        }
        return hitAny
    }

    public func beginOrUpdateInteraction(at point: CGPoint, timestamp: TimeInterval = Date().timeIntervalSinceReferenceDate) {
        lock.lock()
        if currentConfig.ballEnabled {
            let nearBall = hypot(point.x - snapshot.ball.x, point.y - snapshot.ball.y) <= 18
            if snapshot.ball.isGrabbedByMouse || nearBall {
                if !snapshot.ball.isGrabbedByMouse {
                    snapshot.ball.isGrabbedByMouse = true
                    lastDragPoint = point
                    lastDragTimestamp = timestamp
                } else {
                    let dt = max(0.008, timestamp - lastDragTimestamp)
                    let vx = (point.x - lastDragPoint.x) / CGFloat(dt)
                    let vy = (point.y - lastDragPoint.y) / CGFloat(dt)
                    snapshot.ball.vx = max(-380, min(380, vx * 0.55))
                    snapshot.ball.vy = max(-320, min(320, vy * 0.55))
                    lastDragPoint = point
                    lastDragTimestamp = timestamp
                }
                snapshot.ball.x = min(currentGeometry.maxWalkX - 8, max(currentGeometry.minWalkX + 8, point.x))
                snapshot.ball.y = min(currentGeometry.canvasHeight - 6, max(6, point.y))
                lock.unlock()
                return
            }
        }
        lock.unlock()
        _ = petAnimal(at: point)
    }

    public func endBallDrag() {
        lock.lock()
        let wasGrabbed = snapshot.ball.isGrabbedByMouse
        snapshot.ball.isGrabbedByMouse = false
        if wasGrabbed {
            for i in snapshot.pets.indices where snapshot.pets[i].species != .parrot {
                snapshot.pets[i].perchY = 0
                snapshot.pets[i].state = .chasingBall
                snapshot.pets[i].kicksRemaining = 3
                snapshot.pets[i].stateTimer = 0
            }
        }
        lock.unlock()
    }

    /// Сигнал от фонового ИИ-агента (Claude Code / Codex): питомцы радостно подпрыгивают с флажком!
    public func celebrateAgentEvent(agentName: String) {
        lock.lock()
        for i in snapshot.pets.indices {
            snapshot.pets[i].jumpY = -8.5
            snapshot.pets[i].agentAlertGlow = 4.0
            spawnParticle(x: snapshot.pets[i].x, y: snapshot.pets[i].y - 22, text: "⚑", life: 2.0)
        }
        lock.unlock()
    }

    public func tossBallNow() {
        lock.lock()
        let g = currentGeometry
        snapshot.ball.isGrabbedByMouse = false
        snapshot.ball.x = g.islandLeft + g.islandWidth * 0.5
        snapshot.ball.y = g.groundY(at: snapshot.ball.x) - 18
        snapshot.ball.vx = (nextUnitRandom() > 0.5 ? 1 : -1) * 105
        snapshot.ball.vy = -90
        for i in snapshot.pets.indices where snapshot.pets[i].species != .parrot {
            snapshot.pets[i].perchY = 0
            snapshot.pets[i].state = .chasingBall
            snapshot.pets[i].kicksRemaining = 3
            snapshot.pets[i].stateTimer = 0
        }
        lock.unlock()
    }

    public func refillBowlsAndCallToEat() {
        lock.lock()
        snapshot.dogBowlFill = 1.0
        snapshot.catBowlFill = 1.0
        if currentConfig.foodEnabled {
            for i in snapshot.pets.indices {
                snapshot.pets[i].perchY = 0
                snapshot.pets[i].hunger = max(snapshot.pets[i].hunger, 75)
                snapshot.pets[i].state = .goingToBowl
                snapshot.pets[i].targetX = currentGeometry.bowlX(for: snapshot.pets[i].species, selection: currentConfig.selection)
            }
        }
        lock.unlock()
    }

    public func sendPetsHome() {
        lock.lock()
        guard currentConfig.propsEnabled else { lock.unlock(); return }
        for i in snapshot.pets.indices {
            snapshot.pets[i].perchY = 0
            if snapshot.pets[i].species == .parrot {
                snapshot.pets[i].flightStartX = snapshot.pets[i].x
                snapshot.pets[i].targetX = currentGeometry.parrotPerchX
                snapshot.pets[i].state = .flying
                snapshot.pets[i].stateTimer = 0
            } else {
                snapshot.pets[i].state = .goingHome
                snapshot.pets[i].targetX = snapshot.pets[i].species == .cat
                    ? currentGeometry.catHomeX(selection: currentConfig.selection)
                    : currentGeometry.dogHomeX(selection: currentConfig.selection)
            }
        }
        lock.unlock()
    }

    public func advanceAndRead(at timestamp: TimeInterval, beatPulse: Double = 0) -> PetWorldSnapshot {
        lock.lock()
        let prev = lastStepTime
        lastStepTime = timestamp
        let rawDt = prev == 0 ? (1.0 / 30.0) : (timestamp - prev)
        let dt = min(0.08, max(0.004, rawDt))
        stepLocked(dt: dt, beatPulse: beatPulse)
        let out = snapshot
        let shouldPublish = (timestamp - lastSummaryPublish) >= 1.0
        if shouldPublish { lastSummaryPublish = timestamp }
        lock.unlock()

        if shouldPublish {
            let petsCopy = out.pets
            DispatchQueue.main.async {
                if self.uiStatusSummary != petsCopy {
                    self.uiStatusSummary = petsCopy
                }
            }
        }
        return out
    }

    public func stepForTesting(dt: Double, beatPulse: Double = 0) -> PetWorldSnapshot {
        lock.lock()
        stepLocked(dt: dt, beatPulse: beatPulse)
        let out = snapshot
        lock.unlock()
        return out
    }

    private func stepLocked(dt: Double, beatPulse: Double) {
        let g = currentGeometry
        let cfg = currentConfig
        guard cfg.selection.isEnabled else { return }

        // 1. Маятник помпона на когтеточке
        let accel = -18.0 * snapshot.pomPomAngle - 3.0 * pomPomVelocity
        pomPomVelocity += accel * dt
        snapshot.pomPomAngle += pomPomVelocity * dt

        // 2. Автопополнение мисок
        if cfg.foodEnabled {
            if snapshot.dogBowlFill < 0.15 || snapshot.catBowlFill < 0.15 {
                bowlRefillTimer += dt
                if bowlRefillTimer >= 18.0 {
                    snapshot.dogBowlFill = 1.0
                    snapshot.catBowlFill = 1.0
                    bowlRefillTimer = 0
                }
            } else {
                bowlRefillTimer = 0
            }
        }

        // 3. Физика мячика (если он сейчас не зажат курсором мыши)
        if cfg.ballEnabled && !snapshot.ball.isGrabbedByMouse {
            let minBallX = max(g.minWalkX + 12, g.islandLeft - 48)
            let maxBallX = min(g.maxWalkX - 12, g.islandRight + 48)

            snapshot.ball.vy += 320.0 * CGFloat(dt)
            snapshot.ball.x += snapshot.ball.vx * CGFloat(dt)
            snapshot.ball.y += snapshot.ball.vy * CGFloat(dt)
            snapshot.ball.rotation += Double(snapshot.ball.vx) * dt * 0.18

            if snapshot.ball.x < minBallX {
                snapshot.ball.x = minBallX
                snapshot.ball.vx = abs(snapshot.ball.vx) * 0.74
            } else if snapshot.ball.x > maxBallX {
                snapshot.ball.x = maxBallX
                snapshot.ball.vx = -abs(snapshot.ball.vx) * 0.74
            }

            let floorY = g.groundY(at: snapshot.ball.x) - snapshot.ball.radius
            if snapshot.ball.y >= floorY {
                snapshot.ball.y = floorY
                if snapshot.ball.vy > 22 {
                    snapshot.ball.vy = -snapshot.ball.vy * 0.58
                } else {
                    snapshot.ball.vy = 0
                }
                snapshot.ball.vx *= CGFloat(pow(0.22, dt))
                if abs(snapshot.ball.vx) < 2.0 { snapshot.ball.vx = 0 }
            }
        }

        // 4. Частицы
        for idx in snapshot.particles.indices.reversed() {
            snapshot.particles[idx].age += dt
            snapshot.particles[idx].y += snapshot.particles[idx].vy * CGFloat(dt)
            if snapshot.particles[idx].age >= snapshot.particles[idx].life {
                snapshot.particles.remove(at: idx)
            }
        }

        if musicNoteCooldown > 0 { musicNoteCooldown -= dt }

        // 5. Поведение каждого питомца + реакция на бит музыки
        let nightSlowdown: CGFloat = cfg.nightLanternOn ? 0.82 : 1.0
        let paceMul = cfg.pace.speedMultiplier * nightSlowdown

        for i in snapshot.pets.indices {
            var pet = snapshot.pets[i]

            if pet.agentAlertGlow > 0 {
                pet.agentAlertGlow = max(0, pet.agentAlertGlow - dt)
            }

            // Пританцовывание в такт реальному басу из AudioBeatService!
            if cfg.musicPlaying && beatPulse > 0.28 && pet.state != .restingAtHome {
                let targetBounce = -CGFloat(min(1.0, beatPulse)) * 4.2
                pet.danceBounce = pet.danceBounce * 0.55 + targetBounce * 0.45
                if beatPulse > 0.65 && musicNoteCooldown <= 0 && nextUnitRandom() < 0.35 {
                    spawnParticle(x: pet.x, y: pet.y + pet.perchY - 18, text: "♪", life: 1.1)
                    musicNoteCooldown = 1.4
                }
            } else {
                pet.danceBounce *= 0.72
            }

            // Голод и энергия (робо-пёс заряжается быстрее, лиса и корги энергичнее)
            if cfg.foodEnabled && pet.state != .eating {
                pet.hunger = min(100, pet.hunger + dt * 1.35 * Double(paceMul))
            } else if !cfg.foodEnabled {
                pet.hunger = 0
            }

            if pet.state != .restingAtHome {
                let drain = (pet.state == .chasingBall ? 1.7 : 0.70) * dt
                pet.energy = max(0, pet.energy - drain)
            }

            if pet.jumpY < 0 {
                pet.jumpY = min(0, pet.jumpY + CGFloat(dt * 42.0))
            }

            if !cfg.foodEnabled && (pet.state == .goingToBowl || pet.state == .eating) {
                pet.state = .strolling
                pet.targetX = pickStrollTarget(around: g)
            }
            if !cfg.ballEnabled && pet.state == .chasingBall {
                pet.state = .strolling
                pet.targetX = pickStrollTarget(around: g)
            }
            if !cfg.propsEnabled && (pet.state == .goingHome || pet.state == .restingAtHome || pet.state == .scratchingPost) {
                pet.perchY = 0
                pet.state = .strolling
                pet.targetX = pickStrollTarget(around: g)
            }

            let speciesSpeed: CGFloat = {
                switch pet.species {
                case .dog: return 46.0
                case .cat: return 42.0
                case .fox: return 50.0
                case .robodog: return 44.0
                case .parrot: return 36.0
                }
            }()
            let baseSpeed = speciesSpeed * paceMul

            switch pet.state {
            case .beingPetted:
                pet.tailPhase += dt * 20.0
                pet.wingFlapPhase += dt * 18.0
                pet.stateTimer -= dt
                if Int((pet.stateTimer + dt) * 2.5) != Int(pet.stateTimer * 2.5) {
                    spawnParticle(x: pet.x + randomRange(-5, 5), y: pet.y + pet.perchY - 18, text: "♥", life: 1.1)
                }
                if pet.stateTimer <= 0 {
                    pet.state = .strolling
                    pet.targetX = pickStrollTarget(around: g)
                }

            case .flying:
                // Попугай перелетает красивой дугой с одного плеча острова на другое!
                pet.wingFlapPhase += dt * 26.0
                let totalDist = max(20, abs(pet.targetX - pet.flightStartX))
                let flySpeed: CGFloat = 115.0 * paceMul
                let dx = pet.targetX - pet.x
                pet.facingRight = dx >= 0
                let step = min(abs(dx), flySpeed * CGFloat(dt)) * (dx >= 0 ? 1 : -1)
                pet.x += step
                let progress = min(1.0, max(0.0, abs(pet.x - pet.flightStartX) / totalDist))
                let baseGround = g.groundY(at: pet.x)
                let arcLift = sin(Double(progress) * .pi) * 26.0
                pet.y = baseGround
                pet.perchY = -CGFloat(arcLift)
                if abs(dx) <= 3.0 {
                    pet.x = pet.targetX
                    pet.y = g.groundY(at: pet.x)
                    pet.perchY = (cfg.propsEnabled && abs(pet.x - g.parrotPerchX) < 6) ? -14 : 0
                    pet.state = (pet.perchY < 0) ? .restingAtHome : .sitting
                    pet.stateTimer = 2.8
                }

            case .strolling:
                pet.perchY = 0
                pet.tailPhase += dt * (pet.species == .cat ? 4.2 : 8.5)
                pet.wingFlapPhase += dt * 5.0

                let isCatBowl = (pet.species == .cat || pet.species == .parrot)
                let bowlFill = isCatBowl ? snapshot.catBowlFill : snapshot.dogBowlFill
                if cfg.foodEnabled && pet.hunger >= 64 && bowlFill > 0.08 {
                    pet.state = .goingToBowl
                    pet.targetX = g.bowlX(for: pet.species, selection: cfg.selection)
                    break
                }

                if cfg.propsEnabled && pet.energy <= 26 {
                    if pet.species == .parrot {
                        pet.flightStartX = pet.x
                        pet.targetX = g.parrotPerchX
                        pet.state = .flying
                    } else {
                        pet.state = .goingHome
                        pet.targetX = pet.species == .cat
                            ? g.catHomeX(selection: cfg.selection)
                            : g.dogHomeX(selection: cfg.selection)
                    }
                    break
                }

                // Попугай предпочитает перелетать большие расстояния по воздуху
                if pet.species == .parrot && abs(pet.targetX - pet.x) > 95 {
                    pet.flightStartX = pet.x
                    pet.state = .flying
                    break
                }

                let arrived = movePet(&pet, toward: pet.targetX, speed: baseSpeed, dt: dt, geometry: g)
                if arrived {
                    let roll = nextUnitRandom()
                    if cfg.ballEnabled && pet.species != .parrot && roll < 0.34 {
                        pet.state = .chasingBall
                        pet.kicksRemaining = Int(nextUnitRandom() * 3.0) + 2
                        pet.stateTimer = 0
                    } else if cfg.propsEnabled && pet.species == .cat && roll < 0.52 {
                        pet.state = .goingHome
                        pet.targetX = g.catHomeX(selection: cfg.selection)
                    } else if pet.species == .parrot && roll < 0.48 {
                        pet.flightStartX = pet.x
                        pet.targetX = pickStrollTarget(around: g)
                        pet.state = .flying
                    } else if roll < 0.74 {
                        pet.state = .sitting
                        pet.stateTimer = 1.6 + nextUnitRandom() * 2.0
                    } else {
                        pet.targetX = pickStrollTarget(around: g)
                    }
                }

            case .sitting:
                pet.perchY = 0
                pet.tailPhase += dt * 5.0
                pet.stateTimer -= dt
                if cfg.ballEnabled && pet.species != .parrot && abs(snapshot.ball.vx) > 25 && abs(snapshot.ball.x - pet.x) < 95 && nextUnitRandom() < 0.10 {
                    pet.state = .chasingBall
                    pet.kicksRemaining = 2
                } else if pet.stateTimer <= 0 {
                    pet.state = .strolling
                    pet.targetX = pickStrollTarget(around: g)
                }

            case .chasingBall:
                pet.perchY = 0
                pet.tailPhase += dt * 14.0
                pet.stateTimer += dt
                let reached = movePet(&pet, toward: snapshot.ball.x, speed: baseSpeed * 1.62, dt: dt, geometry: g)
                if !snapshot.ball.isGrabbedByMouse && (reached || abs(pet.x - snapshot.ball.x) <= 14) {
                    let center = g.islandLeft + g.islandWidth * 0.5
                    let preferredDir: CGFloat = snapshot.ball.x < center - 20 ? 1.0 : (snapshot.ball.x > center + 20 ? -1.0 : (pet.facingRight ? 1.0 : -1.0))
                    snapshot.ball.vx = preferredDir * randomRange(78, 136)
                    snapshot.ball.vy = -randomRange(68, 108)
                    pet.facingRight = preferredDir > 0
                    pet.jumpY = -6.5
                    pet.kicksRemaining -= 1
                    spawnParticle(x: snapshot.ball.x, y: snapshot.ball.y - 6, text: "✦", life: 0.7)

                    if pet.kicksRemaining <= 0 || pet.stateTimer > 9.0 {
                        pet.state = .strolling
                        pet.targetX = pickStrollTarget(around: g)
                    }
                } else if pet.stateTimer > 10.0 {
                    pet.state = .strolling
                    pet.targetX = pickStrollTarget(around: g)
                }

            case .goingToBowl:
                pet.perchY = 0
                pet.tailPhase += dt * 11.0
                let bowlX = g.bowlX(for: pet.species, selection: cfg.selection)
                if pet.species == .parrot && abs(bowlX - pet.x) > 80 {
                    pet.flightStartX = pet.x
                    pet.targetX = bowlX - 8
                    pet.state = .flying
                    break
                }
                let stopOffset: CGFloat = pet.x < bowlX ? -11 : 11
                let arrived = movePet(&pet, toward: bowlX + stopOffset, speed: baseSpeed * 1.25, dt: dt, geometry: g)
                if arrived {
                    pet.facingRight = pet.x < bowlX
                    pet.state = .eating
                    pet.stateTimer = 3.6
                    pet.headBob = 0
                }

            case .eating:
                pet.headBob += dt * 11.5
                pet.tailPhase += dt * 12.0
                pet.stateTimer -= dt
                pet.hunger = max(0, pet.hunger - dt * 28.0)
                if pet.species == .cat || pet.species == .parrot {
                    snapshot.catBowlFill = max(0.05, snapshot.catBowlFill - dt * 0.11)
                } else {
                    snapshot.dogBowlFill = max(0.05, snapshot.dogBowlFill - dt * 0.11)
                }
                if pet.stateTimer <= 0 {
                    pet.hunger = 0
                    pet.headBob = 0
                    spawnParticle(x: pet.x, y: pet.y - 20, text: "♥", life: 1.4)
                    pet.state = .strolling
                    pet.targetX = pickStrollTarget(around: g)
                }

            case .goingHome:
                pet.perchY = 0
                pet.tailPhase += dt * 6.0
                let homeX = pet.species == .cat
                    ? g.catHomeX(selection: cfg.selection)
                    : g.dogHomeX(selection: cfg.selection)
                let stopX = pet.species == .cat ? (homeX - 10) : (homeX + 8)
                let arrived = movePet(&pet, toward: stopX, speed: baseSpeed, dt: dt, geometry: g)
                if arrived {
                    if pet.species == .cat && pet.energy > 35 {
                        pet.facingRight = true
                        pet.state = .scratchingPost
                        pet.stateTimer = 4.2
                        pet.scratchPhase = 0
                        pomPomVelocity += 9.5
                    } else {
                        if pet.species == .cat {
                            pet.x = homeX
                            pet.y = g.groundY(at: homeX)
                            pet.perchY = -20
                        }
                        pet.state = .restingAtHome
                        pet.stateTimer = 6.5
                    }
                }

            case .scratchingPost:
                let prevScratch = Int(pet.scratchPhase / 2.2)
                pet.scratchPhase += dt * 12.0
                if Int(pet.scratchPhase / 2.2) > prevScratch {
                    pomPomVelocity += (nextUnitRandom() > 0.5 ? 1 : -1) * 8.5
                }
                pet.tailPhase += dt * 8.0
                pet.stateTimer -= dt
                if pet.stateTimer <= 0 {
                    if pet.energy < 42 {
                        let homeX = g.catHomeX(selection: cfg.selection)
                        pet.x = homeX
                        pet.y = g.groundY(at: homeX)
                        pet.perchY = -20
                        pet.state = .restingAtHome
                        pet.stateTimer = 5.5
                    } else {
                        pet.state = .strolling
                        pet.targetX = pickStrollTarget(around: g)
                    }
                }

            case .restingAtHome:
                let prevTick = Int(pet.stateTimer / 1.6)
                pet.stateTimer -= dt
                pet.energy = min(100, pet.energy + dt * 16.0)
                if pet.species != .parrot && Int(max(0, pet.stateTimer) / 1.6) < prevTick {
                    spawnParticle(x: pet.x + 6, y: pet.y + pet.perchY - 16, text: "z", life: 1.5)
                }
                if pet.stateTimer <= 0 {
                    pet.energy = 100
                    pet.perchY = 0
                    pet.jumpY = -4
                    pet.state = .strolling
                    pet.targetX = pickStrollTarget(around: g)
                }
            }

            snapshot.pets[i] = pet
        }
    }

    private func movePet(_ pet: inout PetActor, toward targetX: CGFloat, speed: CGFloat, dt: Double, geometry: PetPerimeterGeometry) -> Bool {
        let clampedTarget = min(geometry.maxWalkX, max(geometry.minWalkX, targetX))
        let dx = clampedTarget - pet.x
        if abs(dx) <= 2.5 {
            pet.x = clampedTarget
            pet.y = geometry.groundY(at: pet.x)
            return true
        }
        pet.facingRight = dx > 0
        let prevY = pet.y
        let stepX = min(abs(dx), speed * CGFloat(dt)) * (dx > 0 ? 1 : -1)
        pet.x = min(geometry.maxWalkX, max(geometry.minWalkX, pet.x + stepX))
        pet.y = geometry.groundY(at: pet.x)

        let slopeBoost = abs(pet.y - prevY) > 0.4 ? 1.35 : 1.0
        pet.walkPhase += Double(abs(stepX)) * 0.42 * slopeBoost
        return abs(clampedTarget - pet.x) <= 2.5
    }

    private func pickStrollTarget(around g: PetPerimeterGeometry) -> CGFloat {
        let zone = nextUnitRandom()
        if zone < 0.25 {
            return randomRange(g.minWalkX + 12, max(g.minWalkX + 20, g.islandLeft - 24))
        } else if zone < 0.75 {
            return randomRange(g.islandLeft + 10, g.islandRight - 10)
        } else {
            return randomRange(min(g.maxWalkX - 20, g.islandRight + 24), g.maxWalkX - 12)
        }
    }

    private func spawnParticle(x: CGFloat, y: CGFloat, text: String, life: Double) {
        guard snapshot.particles.count < 16 else { return }
        snapshot.particles.append(PetParticle(x: x, y: y, vy: -14, text: text, age: 0, life: life))
    }
}
