import Foundation
import IOKit

/// How this Mac's GPU is described to games that use MetalFX. Games choose their automatic settings by looking the
/// card's number up in a list, and no list has an Apple GPU in it, so they get the number of the nearest NVIDIA card
/// that has DLSS. The name is only for people to read, so it says what the GPU really is first.
enum GraphicsCard {
    /// "device ID;name", as the engine wants it in PORT_GPU.
    static let description = describe(chip: chip, cores: cores)

    static func describe(chip: String, cores: Int) -> String {
        let card = nearest(to: speed(chip: chip, cores: cores))
        return "\(card.id);\(chip) (\(card.name))"
    }

    /// A rough figure for how fast the GPU is, in thousands of Geekbench Metal points: cores, times what one core of
    /// that generation manages. A chip newer than this list counts as the newest one on it.
    private static func speed(chip: String, cores: Int) -> Double {
        let perCore: [Int: Double] = [1: 4.0, 2: 4.6, 3: 4.8, 4: 5.7, 5: 7.5]
        let generation = chip.split(separator: " ").compactMap { $0.hasPrefix("M") ? Int($0.dropFirst()) : nil }.first ?? 1
        return Double(cores) * perCore[min(max(generation, 1), 5)]!
    }

    /// Set a little low on purpose: a game runs slower through the engine than the same card would run it in Windows.
    private static func nearest(to speed: Double) -> (id: String, name: String) {
        switch speed {
        case ..<100: ("0x2507", "NVIDIA GeForce RTX 3050")
        case ..<180: ("0x2882", "NVIDIA GeForce RTX 4060")
        case ..<320: ("0x2786", "NVIDIA GeForce RTX 4070")
        default: ("0x2704", "NVIDIA GeForce RTX 4080")
        }
    }

    private static var chip: String {
        var size = 0
        sysctlbyname("machdep.cpu.brand_string", nil, &size, nil, 0)
        guard size > 0 else { return "Apple GPU" }
        var buffer = [CChar](repeating: 0, count: size)
        sysctlbyname("machdep.cpu.brand_string", &buffer, &size, nil, 0)
        return String(cString: buffer)
    }

    private static var cores: Int {
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AGXAccelerator"))
        guard service != 0 else { return 8 }
        defer { IOObjectRelease(service) }
        return IORegistryEntryCreateCFProperty(service, "gpu-core-count" as CFString, kCFAllocatorDefault, 0)?
            .takeRetainedValue() as? Int ?? 8
    }
}
