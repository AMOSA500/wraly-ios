import Foundation

/// Where to hold the phone for a thing: the camera angle a photographer would
/// shoot it from, a level phone, and the object whole and filling the frame.
///
/// Pitch is the lens angle: 0 = level, −90 = straight down.
public struct ObjectAngleAdvisor: Sendable {
    public init() {}

    /// The lens angles that suit each kind of thing, in degrees (−90 = straight down).
    /// Food has two good angles — overhead and a low 45° — so it has two bands.
    public static func targetPitch(for kind: SubjectKind) -> [ClosedRange<Double>] {
        switch kind {
        case .food: return [-90 ... -75, -60 ... -30]
        case .document: return [-90 ... -78]
        case .product: return [-40 ... -10]
        case .pet: return [-20 ... 10]
        case .flower: return [-50 ... 10]
        case .motion: return [-15 ... 15]
        default: return []
        }
    }

    /// A short label for the angle to aim for, shown next to the level line.
    public static func targetLabel(for kind: SubjectKind) -> String? {
        switch kind {
        case .food: return "90° or 45°"
        case .document: return "90°"
        case .product: return "15–30°"
        case .pet, .motion: return "Level"
        case .flower: return "0–45°"
        default: return nil
        }
    }

    public static func isOnTarget(pitch: Double, kind: SubjectKind) -> Bool {
        targetPitch(for: kind).contains { $0.contains(pitch) }
    }

    public func evaluate(_ s: FrameSnapshot, kind: SubjectKind) -> [Guidance] {
        var out: [Guidance] = []
        if let att = s.attitude {
            if let g = angle(att.pitchDegrees, kind: kind) { out.append(g) }
            // Near flat the roll reading means nothing (the phone is turning about gravity).
            if att.pitchDegrees > -60, abs(att.rollDegrees) > 2.5 {
                out.append(Guidance("obj.level", .cameraAngle, abs(att.rollDegrees) > 6 ? .fix : .tip, .photographer,
                                    att.rollDegrees > 0 ? "Level the phone — turn it slightly left" : "Level the phone — turn it slightly right",
                                    reason: "Table edges, shelves and the horizon behind it show any tilt. Line them up with the level line.",
                                    cue: att.rollDegrees > 0 ? .rotateCounterClockwise : .rotateClockwise))
            }
        }
        out += framing(s, kind: kind)
        return out
    }

    // MARK: Angle

    func angle(_ pitch: Double, kind: SubjectKind) -> Guidance? {
        let bands = Self.targetPitch(for: kind)
        guard !bands.isEmpty, !Self.isOnTarget(pitch: pitch, kind: kind) else { return nil }
        // How far from the nearest good angle.
        let miss = bands.map { pitch < $0.lowerBound ? $0.lowerBound - pitch : pitch - $0.upperBound }.min() ?? 0
        let severity: Severity = miss > 12 ? .fix : .tip
        let down = Int((-pitch).rounded())

        switch kind {
        case .food:
            if pitch > -30 {
                return Guidance("obj.angle", .cameraAngle, severity, .photographer,
                                "Tilt down to 45° over the food",
                                reason: "Tall food (burgers, drinks, cakes) looks best from a low 45°; flat dishes from straight above. Now \(down)°.",
                                cue: .tiltDown)
            }
            return Guidance("obj.angle", .cameraAngle, severity, .photographer,
                            "Go straight overhead — or back to 45°",
                            reason: "In between, plates turn into ovals. Flat dishes: hold the phone flat above them. Tall food: drop back to 45°. Now \(down)°.",
                            cue: .tiltDown)
        case .document:
            return Guidance("obj.angle", .cameraAngle, severity, .photographer,
                            "Hold the phone flat above the page",
                            reason: "Straight down keeps the text square and evenly sharp. Light from the side avoids your own shadow. Now \(down)°, aim for 90°.",
                            cue: .tiltDown)
        case .product:
            if pitch < -40 {
                return Guidance("obj.angle", .cameraAngle, severity, .photographer,
                                "Lower the phone — look across at it",
                                reason: "From high above, objects look flat and lose their shape. Bring the lens down until you look down only 15–30°.",
                                cue: .lowerPhone)
            }
            return Guidance("obj.angle", .cameraAngle, severity, .photographer,
                            "Raise the phone and look down slightly",
                            reason: "A slight downward angle (15–30°) shows the top and front together, the way products are shot for shops.",
                            cue: .raisePhone)
        case .pet:
            if pitch < -20 {
                return Guidance("obj.angle", .cameraAngle, severity, .photographer,
                                "Get down to their eye level",
                                reason: "From above, pets look small and the photo looks like yours, not theirs. Crouch until the lens is level with their eyes.",
                                cue: .lowerPhone)
            }
            return Guidance("obj.angle", .cameraAngle, severity, .photographer,
                            "Don't aim up — keep the lens level",
                            reason: "Lens level with their eyes, phone upright.",
                            cue: .tiltDown)
        case .flower:
            if pitch < -50 {
                return Guidance("obj.angle", .cameraAngle, severity, .photographer,
                                "Get lower — level with the bloom",
                                reason: "From above, flowers flatten against the ground. Get down beside it so the background falls away.",
                                cue: .lowerPhone)
            }
            return Guidance("obj.angle", .cameraAngle, severity, .photographer,
                            "Tilt down a little toward the bloom",
                            reason: "Level with or slightly above the flower shows its face.",
                            cue: .tiltDown)
        case .motion:
            return Guidance("obj.angle", .cameraAngle, severity, .photographer,
                            pitch > 0 ? "Keep the phone level — don't tilt up" : "Keep the phone level — don't tilt down",
                            reason: "Hold the phone level and turn your whole body to follow the subject.",
                            cue: pitch > 0 ? .tiltDown : .tiltUp)
        default:
            return nil
        }
    }

    // MARK: Framing

    func framing(_ s: FrameSnapshot, kind: SubjectKind) -> [Guidance] {
        // Pets and moving things are framed by following them; documents fill the frame anyway.
        guard [.product, .food, .flower].contains(kind), let box = s.salientObject else { return [] }
        let e = 0.01
        let left = box.minX < e, right = box.maxX > 1 - e, top = box.minY < e, bottom = box.maxY > 1 - e
        let name = kind == .product ? "object" : kind.title.lowercased()

        if (left && right) || (top && bottom) || box.width * box.height > 0.8 {
            return [Guidance("obj.cut", .framing, .fix, .photographer,
                             "Step back — the \(name) is cut off",
                             reason: "Leave a little space all round so the whole \(name) is in the picture.",
                             cue: .moveBack)]
        }
        // Touching one edge: aim toward it to bring it in.
        if left || right {
            return [Guidance("obj.edge", .framing, .fix, .photographer,
                             left ? "Aim a little left — it's at the edge" : "Aim a little right — it's at the edge",
                             reason: "Part of the \(name) is outside the frame.",
                             cue: left ? .moveLeft : .moveRight)]
        }
        if top || bottom {
            return [Guidance("obj.edge", .framing, .fix, .photographer,
                             top ? "Aim a little higher — it's at the edge" : "Aim a little lower — it's at the edge",
                             reason: "Part of the \(name) is outside the frame.",
                             cue: top ? .tiltUp : .tiltDown)]
        }
        if box.width * box.height < 0.05 {
            return [Guidance("obj.small", .framing, .tip, .photographer,
                             "Move closer — fill more of the frame",
                             reason: "The \(name) is small in the picture. Get closer until it fills about half the frame.",
                             cue: .moveCloser)]
        }
        return []
    }
}
