import CoreLocation
import CoreMotion
import Foundation
import WralyCore

/// Phone attitude (level, tilt, shake) from CoreMotion and, if the user allows
/// location, the sun's position relative to where the lens is pointing.
final class SensorMonitor: NSObject, CLLocationManagerDelegate, @unchecked Sendable {
    private let motion = CMMotionManager()
    private let location = CLLocationManager()
    private let lock = NSLock()
    private var _attitude: DeviceAttitude?
    private var _heading: Double?
    private var _coordinate: CLLocationCoordinate2D?
    private var _sun: SunPosition?
    private var sunComputedAt = Date.distantPast

    var attitude: DeviceAttitude? {
        lock.withLock {
            guard var a = _attitude else { return nil }
            a.headingDegrees = _heading
            return a
        }
    }

    /// Sun position with `relativeToCamera` filled in when a compass heading exists.
    var sun: SunPosition? {
        lock.withLock {
            guard let coord = _coordinate else { return nil }
            if Date().timeIntervalSince(sunComputedAt) > 60 || _sun == nil {
                _sun = SunPosition.compute(date: Date(), latitude: coord.latitude, longitude: coord.longitude)
                sunComputedAt = Date()
            }
            return _sun?.withCamera(heading: _heading)
        }
    }

    func start() {
        if motion.isDeviceMotionAvailable {
            motion.deviceMotionUpdateInterval = 1.0 / 30
            motion.startDeviceMotionUpdates(to: OperationQueue()) { [weak self] m, _ in
                guard let self, let m else { return }
                let g = m.gravity
                // Back camera looks along −z. Upright phone: g ≈ (0, −1, 0).
                // Lens pitch (positive = pointing up) and roll (positive = clockwise).
                let pitch = atan2(g.z, hypot(g.x, g.y)) * 180 / .pi
                let rawRoll = atan2(g.x, -g.y) * 180 / .pi
                let r = m.rotationRate
                let shake = sqrt(r.x * r.x + r.y * r.y + r.z * r.z)
                var changed: FrameOrientation?
                self.lock.withLock {
                    let prev = self._attitude
                    // Only truly flat (within ~15° of facing the floor or sky) hides which way up the phone is.
                    // Selfies are often held tilted far back; the sideways tilt still reads fine there.
                    let o = Self.orientation(rawRoll: rawRoll, flat: hypot(g.x, g.y) < 0.25, current: prev?.orientation ?? .portrait)
                    if o != prev?.orientation { changed = o }
                    let roll = rawRoll - o.degrees
                    // Light smoothing so the level indicator doesn't jitter (restart after a turn).
                    let p = o == prev?.orientation ? prev : nil
                    let k = 0.25
                    var a = DeviceAttitude(
                        pitchDegrees: prev.map { $0.pitchDegrees + (pitch - $0.pitchDegrees) * k } ?? pitch,
                        rollDegrees: p.map { $0.rollDegrees + (roll - $0.rollDegrees) * k } ?? roll,
                        shake: prev.map { $0.shake + (shake - $0.shake) * 0.3 } ?? shake)
                    a.orientation = o
                    self._attitude = a
                }
                if let changed {
                    DispatchQueue.main.async { self.location.headingOrientation = Self.headingOrientation(changed) }
                }
            }
        }

        location.delegate = self
        location.desiredAccuracy = kCLLocationAccuracyKilometer
        location.headingOrientation = .portrait
        switch location.authorizationStatus {
        case .notDetermined: location.requestWhenInUseAuthorization()
        case .authorizedAlways, .authorizedWhenInUse: beginLocation()
        default: break
        }
    }

    /// Portrait or sideways, with a dead band so it doesn't flicker near 45°.
    /// Flat (pointing at the floor/sky) or upside down keeps the last orientation.
    static func orientation(rawRoll: Double, flat: Bool, current: FrameOrientation) -> FrameOrientation {
        guard !flat, abs(rawRoll - current.degrees) > 55 else { return current }
        if abs(rawRoll) < 40 { return .portrait }
        if rawRoll > 50 && rawRoll < 130 { return .landscapeClockwise }
        if rawRoll < -50 && rawRoll > -130 { return .landscapeCounterClockwise }
        return current
    }

    static func headingOrientation(_ o: FrameOrientation) -> CLDeviceOrientation {
        switch o {
        case .portrait: return .portrait
        case .landscapeClockwise: return .landscapeRight        // home side on the left
        case .landscapeCounterClockwise: return .landscapeLeft  // home side on the right
        }
    }

    func stop() {
        motion.stopDeviceMotionUpdates()
        location.stopUpdatingHeading()
        location.stopUpdatingLocation()
    }

    private func beginLocation() {
        location.startUpdatingLocation()
        if CLLocationManager.headingAvailable() { location.startUpdatingHeading() }
    }

    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        if manager.authorizationStatus == .authorizedWhenInUse || manager.authorizationStatus == .authorizedAlways {
            beginLocation()
        }
    }

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let c = locations.last?.coordinate else { return }
        lock.withLock { _coordinate = c; _sun = nil }
        // Coarse position is enough for the sun; stop the GPS to save battery.
        manager.stopUpdatingLocation()
    }

    func locationManager(_ manager: CLLocationManager, didUpdateHeading newHeading: CLHeading) {
        let h = newHeading.trueHeading >= 0 ? newHeading.trueHeading : newHeading.magneticHeading
        lock.withLock { _heading = h }
    }
}
