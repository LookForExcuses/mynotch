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

    public func label(for species: PetSpecies) -> String {
        switch self {
        case .strolling: return "Гуляет вокруг острова"
        case .sitting: return "Сидит и наблюдает"
        case .chasingBall: return "Играет с мячиком"
        case .goingToBowl: return "Бежит к миске"
        case .eating: return "Кушает из миски"
        case .goingHome: return species == .dog ? "Идёт к своей будке" : "Идёт к когтеточке"
        case .restingAtHome: return species == .dog ? "Дремлет у будки" : "Спит на когтеточке"
        case .scratchingPost: return "Точит когти и бьёт помпон"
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

    public init(
        selection: PetSelection = .both,
        foodEnabled: Bool = true,
        foodKind: PetFoodKind = .kibble,
        ballEnabled: Bool = true,
        propsEnabled: Bool = true,
        pace: PetActivityPace = .normal,
        scale: CGFloat = 1.0
    ) {
        self.selection = selection
        self.foodEnabled = foodEnabled
        self.foodKind = foodKind
        self.ballEnabled = ballEnabled
        self.propsEnabled = propsEnabled
        self.pace = pace
        self.scale = scale
    }
}

/// Геометрия маршрута вокруг динамического острова (левое плечо меню-бара, обход снизу под островом, правое плечо).
public struct PetPerimeterGeometry: Equatable {
    public static let shoulderWidth: CGFloat = 148
    public static let bottomMargin: CGFloat = 42

    public let islandWidth: CGFloat
    public let islandHeight: CGFloat
    public let notchHeight: CGFloat

    public init(islandWidth: CGFloat, islandHeight: CGFloat, notchHeight: CGFloat) {
        self.islandWidth = max(120, islandWidth)
        self.islandHeight = max(28, islandHeight)
        self.notchHeight = max(28, notchHeight)
    }

    public var canvasWidth: CGFloat { islandWidth + 2 * Self.shoulderWidth }
    public var canvasHeight: CGFloat { islandHeight + Self.bottomMargin }

    public var islandLeft: CGFloat { Self.shoulderWidth }
    public var islandRight: CGFloat { Self.shoulderWidth + islandWidth }

    public var minWalkX: CGFloat { 22 }
    public var maxWalkX: CGFloat { canvasWidth - 22 }

    /// Высота опоры лап (в координатах сверху вниз): на плечах меню-бара `notchHeight`, под островом `islandHeight + 24`.
    public func groundY(at x: CGFloat) -> CGFloat {
        let shoulderY = notchHeight
        let underY = islandHeight + 24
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
            let s = 0.5 - 0.5 * cos(Double(max(0, min(1, u))) * .pi)
            return underY + CGFloat(s) * (shoulderY - underY)
        }
    }

    public func dogHomeX(selection: PetSelection) -> CGFloat {
        selection == .both ? (islandLeft - 114) : (islandLeft - 96)
    }

    public func catHomeX(selection: PetSelection) -> CGFloat {
        selection == .both ? (islandRight + 114) : (islandRight + 96)
    }

    public func bowlX(for species: PetSpecies, selection: PetSelection) -> CGFloat {
        switch (species, selection) {
        case (.dog, .both): return islandLeft - 68
        case (.cat, .both): return islandRight + 68
        case (.dog, _): return islandRight + 80
        case (.cat, _): return islandLeft - 80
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
    public var jumpY: CGFloat = 0
    public var perchY: CGFloat = 0

    public var state: PetBehaviorState = .strolling
    public var targetX: CGFloat
    public var stateTimer: Double = 0
    public var kicksRemaining: Int = 0

    /// 0 = сыт, 100 = очень голоден
    public var hunger: Double
    /// 100 = полон сил, 0 = устал
    public var energy: Double

    public init(species: PetSpecies, x: CGFloat, y: CGFloat, facingRight: Bool, hunger: Double = 28, energy: Double = 85) {
        self.species = species
        self.x = x
        self.y = y
        self.facingRight = facingRight
        self.targetX = x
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
    public let radius: CGFloat = 5.2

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

/// Движок автономной жизни питомцев вокруг динамического острова.
public final class PetWorldService: ObservableObject {
    public static let shared = PetWorldService()

    @Published public private(set) var uiStatusSummary: [PetActor] = []

    private let lock = NSLock()
    private var snapshot = PetWorldSnapshot()
    private var pomPomVelocity: Double = 0
    private var bowlRefillTimer: Double = 0
    private var lastStepTime: TimeInterval = 0
    private var lastSummaryPublish: TimeInterval = 0
    private var rngState: UInt64 = 0x5EED_CAFE_1234_9876

    public var currentGeometry = PetPerimeterGeometry(islandWidth: 200, islandHeight: 32, notchHeight: 32)
    public var currentConfig = PetWorldConfig()

    public init() {
        resetWorld(geometry: currentGeometry, config: currentConfig)
    }

    private func nextUnitRandom() -> Double {
        // Быстрый детерминированный xorshift64*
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
        currentGeometry = geometry
        currentConfig = config

        if !config.selection.isEnabled {
            snapshot.pets = []
            snapshot.particles = []
            lock.unlock()
            DispatchQueue.main.async { self.uiStatusSummary = [] }
            return
        }

        var updatedPets: [PetActor] = []
        if config.selection.hasDog {
            if var existingDog = snapshot.pets.first(where: { $0.species == .dog }) {
                existingDog.x = min(geometry.maxWalkX, max(geometry.minWalkX, existingDog.x))
                existingDog.y = geometry.groundY(at: existingDog.x)
                updatedPets.append(existingDog)
            } else {
                let startX = geometry.islandLeft - 52
                var dog = PetActor(species: .dog, x: startX, y: geometry.groundY(at: startX), facingRight: true, hunger: 34, energy: 86)
                dog.targetX = geometry.islandLeft + geometry.islandWidth * 0.45
                updatedPets.append(dog)
            }
        }
        if config.selection.hasCat {
            if var existingCat = snapshot.pets.first(where: { $0.species == .cat }) {
                existingCat.x = min(geometry.maxWalkX, max(geometry.minWalkX, existingCat.x))
                existingCat.y = geometry.groundY(at: existingCat.x)
                updatedPets.append(existingCat)
            } else {
                let startX = geometry.islandRight + 52
                var cat = PetActor(species: .cat, x: startX, y: geometry.groundY(at: startX), facingRight: false, hunger: 26, energy: 78)
                cat.targetX = geometry.islandLeft + geometry.islandWidth * 0.60
                updatedPets.append(cat)
            }
        }
        snapshot.pets = updatedPets

        if prevSel != config.selection || snapshot.ball.x < geometry.minWalkX || snapshot.ball.x > geometry.maxWalkX {
            let bx = geometry.islandLeft + geometry.islandWidth * 0.5
            snapshot.ball = PetBall(x: bx, y: geometry.groundY(at: bx) - 5.2)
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

    /// Ручной бросок мячика пользователем: подбрасывает мяч под островом и зовёт питомцев играть.
    public func tossBallNow() {
        lock.lock()
        let g = currentGeometry
        snapshot.ball.x = g.islandLeft + g.islandWidth * 0.5
        snapshot.ball.y = g.groundY(at: snapshot.ball.x) - 18
        snapshot.ball.vx = (nextUnitRandom() > 0.5 ? 1 : -1) * 95
        snapshot.ball.vy = -85
        for i in snapshot.pets.indices {
            snapshot.pets[i].perchY = 0
            snapshot.pets[i].state = .chasingBall
            snapshot.pets[i].kicksRemaining = 3
            snapshot.pets[i].stateTimer = 0
        }
        lock.unlock()
    }

    /// Наполняет миски до краёв и приглашает питомцев перекусить.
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

    /// Отправляет собаку к будке, а кота к когтеточке.
    public func sendPetsHome() {
        lock.lock()
        guard currentConfig.propsEnabled else { lock.unlock(); return }
        for i in snapshot.pets.indices {
            snapshot.pets[i].perchY = 0
            snapshot.pets[i].state = .goingHome
            snapshot.pets[i].targetX = snapshot.pets[i].species == .dog
                ? currentGeometry.dogHomeX(selection: currentConfig.selection)
                : currentGeometry.catHomeX(selection: currentConfig.selection)
        }
        lock.unlock()
    }

    /// Вызывается из TimelineView (~30 FPS): продвигает физику и ИИ на реальный `dt` и возвращает снимок для Canvas.
    public func advanceAndRead(at timestamp: TimeInterval) -> PetWorldSnapshot {
        lock.lock()
        let prev = lastStepTime
        lastStepTime = timestamp
        let rawDt = prev == 0 ? (1.0 / 30.0) : (timestamp - prev)
        let dt = min(0.08, max(0.004, rawDt))
        stepLocked(dt: dt)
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

    /// Детерминированный шаг симуляции (доступен напрямую для модульных автотестов).
    public func stepForTesting(dt: Double) -> PetWorldSnapshot {
        lock.lock()
        stepLocked(dt: dt)
        let out = snapshot
        lock.unlock()
        return out
    }

    private func stepLocked(dt: Double) {
        let g = currentGeometry
        let cfg = currentConfig
        guard cfg.selection.isEnabled else { return }

        // 1. Маятник помпона на когтеточке
        let accel = -18.0 * snapshot.pomPomAngle - 3.0 * pomPomVelocity
        pomPomVelocity += accel * dt
        snapshot.pomPomAngle += pomPomVelocity * dt

        // 2. Автопополнение пустых мисок спустя небольшую паузу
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

        // 3. Физика мячика под островом и на боковых рампах
        if cfg.ballEnabled {
            let minBallX = max(g.minWalkX + 14, g.islandLeft - 38)
            let maxBallX = min(g.maxWalkX - 14, g.islandRight + 38)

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

        // 4. Частицы ("zZz", сердечки сытости, искры удара по мячу)
        for idx in snapshot.particles.indices.reversed() {
            snapshot.particles[idx].age += dt
            snapshot.particles[idx].y += snapshot.particles[idx].vy * CGFloat(dt)
            if snapshot.particles[idx].age >= snapshot.particles[idx].life {
                snapshot.particles.remove(at: idx)
            }
        }

        // 5. Поведение каждого питомца
        let paceMul = cfg.pace.speedMultiplier
        for i in snapshot.pets.indices {
            var pet = snapshot.pets[i]

            // Фоновые потребности
            if cfg.foodEnabled && pet.state != .eating {
                pet.hunger = min(100, pet.hunger + dt * 1.45 * Double(paceMul))
            } else if !cfg.foodEnabled {
                pet.hunger = 0
            }

            if pet.state != .restingAtHome {
                let drain = (pet.state == .chasingBall ? 1.8 : 0.75) * dt
                pet.energy = max(0, pet.energy - drain)
            }

            // Прыжок возвращается к нулю
            if pet.jumpY < 0 {
                pet.jumpY = min(0, pet.jumpY + CGFloat(dt * 42.0))
            }

            // Отмена недоступных состояний, если пользователь отключил еду, мяч или домики в настройках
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

            let baseSpeed: CGFloat = (pet.species == .dog ? 46.0 : 42.0) * paceMul

            switch pet.state {
            case .strolling:
                pet.perchY = 0
                pet.tailPhase += dt * (pet.species == .dog ? 8.5 : 4.2)

                // Приоритетная проверка: проголодался -> идёт к миске
                let bowlFill = pet.species == .dog ? snapshot.dogBowlFill : snapshot.catBowlFill
                if cfg.foodEnabled && pet.hunger >= 64 && bowlFill > 0.08 {
                    pet.state = .goingToBowl
                    pet.targetX = g.bowlX(for: pet.species, selection: cfg.selection)
                    break
                }

                // Устал -> идёт к будке / когтеточке
                if cfg.propsEnabled && pet.energy <= 26 {
                    pet.state = .goingHome
                    pet.targetX = pet.species == .dog
                        ? g.dogHomeX(selection: cfg.selection)
                        : g.catHomeX(selection: cfg.selection)
                    break
                }

                let arrived = movePet(&pet, toward: pet.targetX, speed: baseSpeed, dt: dt, geometry: g)
                if arrived {
                    let roll = nextUnitRandom()
                    if cfg.ballEnabled && roll < 0.34 {
                        pet.state = .chasingBall
                        pet.kicksRemaining = Int(nextUnitRandom() * 3.0) + 2
                        pet.stateTimer = 0
                    } else if cfg.propsEnabled && pet.species == .cat && roll < 0.52 {
                        // Кот любит периодически подойти поточить когти о когтеточку
                        pet.state = .goingHome
                        pet.targetX = g.catHomeX(selection: cfg.selection)
                    } else if roll < 0.74 {
                        pet.state = .sitting
                        pet.stateTimer = 1.6 + nextUnitRandom() * 2.0
                    } else {
                        pet.targetX = pickStrollTarget(around: g)
                    }
                }

            case .sitting:
                pet.perchY = 0
                pet.tailPhase += dt * (pet.species == .dog ? 6.0 : 3.2)
                pet.stateTimer -= dt
                // Если мимо покатился мячик, питомец может сорваться за ним!
                if cfg.ballEnabled && abs(snapshot.ball.vx) > 25 && abs(snapshot.ball.x - pet.x) < 90 && nextUnitRandom() < 0.08 {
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
                if reached || abs(pet.x - snapshot.ball.x) <= 14 {
                    // Удар лапой или носом по мячику!
                    let center = g.islandLeft + g.islandWidth * 0.5
                    let preferredDir: CGFloat = snapshot.ball.x < center - 20 ? 1.0 : (snapshot.ball.x > center + 20 ? -1.0 : (pet.facingRight ? 1.0 : -1.0))
                    snapshot.ball.vx = preferredDir * randomRange(78, 132)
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
                let stopOffset: CGFloat = pet.x < bowlX ? -11 : 11
                let arrived = movePet(&pet, toward: bowlX + stopOffset, speed: baseSpeed * 1.25, dt: dt, geometry: g)
                if arrived {
                    pet.facingRight = pet.x < bowlX
                    pet.state = .eating
                    pet.stateTimer = 3.8
                    pet.headBob = 0
                }

            case .eating:
                pet.headBob += dt * 11.5
                pet.tailPhase += dt * 12.0
                pet.stateTimer -= dt
                pet.hunger = max(0, pet.hunger - dt * 26.0)
                if pet.species == .dog {
                    snapshot.dogBowlFill = max(0.05, snapshot.dogBowlFill - dt * 0.11)
                } else {
                    snapshot.catBowlFill = max(0.05, snapshot.catBowlFill - dt * 0.11)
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
                let homeX = pet.species == .dog
                    ? g.dogHomeX(selection: cfg.selection)
                    : g.catHomeX(selection: cfg.selection)
                let stopX = pet.species == .dog ? (homeX + 8) : (homeX - 10)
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
                            // Кот запрыгивает на верхнюю полочку когтеточки!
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
                    // Удар лапкой по висящему помпону на когтеточке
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
                if Int(max(0, pet.stateTimer) / 1.6) < prevTick {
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

        // При спуске или подъёме по боковой грани раскрытого острова слегка ускоряем перебор лапок
        let slopeBoost = abs(pet.y - prevY) > 0.4 ? 1.35 : 1.0
        pet.walkPhase += Double(abs(stepX)) * 0.42 * slopeBoost
        return abs(clampedTarget - pet.x) <= 2.5
    }

    private func pickStrollTarget(around g: PetPerimeterGeometry) -> CGFloat {
        let zone = nextUnitRandom()
        if zone < 0.25 {
            // Левое плечо у выреза
            return randomRange(g.minWalkX + 12, max(g.minWalkX + 20, g.islandLeft - 24))
        } else if zone < 0.75 {
            // Променад прямо под динамическим островом
            return randomRange(g.islandLeft + 10, g.islandRight - 10)
        } else {
            // Правое плечо у выреза
            return randomRange(min(g.maxWalkX - 20, g.islandRight + 24), g.maxWalkX - 12)
        }
    }

    private func spawnParticle(x: CGFloat, y: CGFloat, text: String, life: Double) {
        guard snapshot.particles.count < 12 else { return }
        snapshot.particles.append(PetParticle(x: x, y: y, vy: -14, text: text, age: 0, life: life))
    }
}
