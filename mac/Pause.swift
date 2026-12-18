import Foundation

// Times are measured in captured audio seconds, not UI timer ticks.
struct PauseDetector {
    var lastVoice: Double?
    var holding = false
    private var floor = 0.0015
    private var consecutive = 0

    mutating func hold() {
        holding = true
        lastVoice = nil
        consecutive = 0
    }

    mutating func update(time: Double, rms: Double) -> Double? {
        let threshold = max(0.005, floor * 3.4)
        floor += (rms - floor) * (rms < floor ? 0.16 : 0.004)
        floor = min(floor, 0.009)
        if rms >= threshold {
            consecutive += 1
            if consecutive >= 2 || lastVoice != nil {
                holding = false
                lastVoice = time
            }
        } else {
            consecutive = 0
        }
        guard let lastVoice, time - lastVoice >= 0.8 else { return nil }
        return max(0, 3.8 - (time - lastVoice))
    }
}
