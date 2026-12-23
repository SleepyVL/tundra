import Foundation

enum SensorGroup: String, Codable, CaseIterable, Sendable
{
    case processor = "Processor"
    case graphics = "Graphics"
    case battery = "Battery"
    case airflow = "Airflow"
    case other = "Other"
}

struct Sensor: Identifiable, Equatable, Sendable
{
    let id: String
    let key: String?
    let name: String
    let group: SensorGroup

    init(_ id: String, _ key: String?, _ name: String, _ group: SensorGroup)
    {
        self.id = id
        self.key = key
        self.name = name
        self.group = group
    }

    static let hottestCore = Sensor("processor-hottest-core", "TCMX", "Hottest core", .processor)
    static let graphicsCard = Sensor("graphics-card", "TGDD", "Graphics card", .graphics)
    static let battery = Sensor("battery-hottest", "TB0T", "Battery", .battery)

    static let graphicsHottest = Sensor("graphics-hottest", nil, "Hottest graphics sensor", .graphics)
    static let graphicsIntel = Sensor("graphics-intel", "TCGC", "Intel built-in graphics", .graphics)

    static let intelCores = (0...8).map
    { number in
        Sensor("processor-core-\(number)", "TC\(number)C", "Core \(number)", .processor)
    }

    static let intel: [Sensor] = [hottestCore] + intelCores + [
        Sensor("processor-nearby", "TC0P", "Next to the processor", .processor),
        Sensor("processor-tcsa", "TCSA", "System agent", .processor),
        Sensor("processor-tcxc", "TCXC", "Processor sensor (TCXC)", .processor),
        Sensor("processor-tc0e", "TC0E", "Processor sensor (TC0E)", .processor),
        Sensor("processor-tc0f", "TC0F", "Processor sensor (TC0F)", .processor),
        Sensor("processor-tc0t", "TC0T", "Processor sensor (TC0T)", .processor),

        graphicsCard,
        Sensor("graphics-nearby", "TG0P", "Next to the graphics card", .graphics),
        graphicsIntel,
        Sensor("graphics-tg1p", "TG1P", "Graphics sensor (TG1P)", .graphics),
        Sensor("graphics-tgde", "TGDE", "Graphics sensor (TGDE)", .graphics),
        Sensor("graphics-tgdf", "TGDF", "Graphics sensor (TGDF)", .graphics),
        Sensor("graphics-tgdt", "TGDT", "Graphics sensor (TGDT)", .graphics),
        Sensor("graphics-tgvf", "TGVF", "Graphics sensor (TGVF)", .graphics),
        Sensor("graphics-tgvp", "TGVP", "Graphics sensor (TGVP)", .graphics),

        battery,
        Sensor("battery-1", "TB1T", "Battery sensor 1", .battery),
        Sensor("battery-2", "TB2T", "Battery sensor 2", .battery),

        Sensor("airflow-left", "TaLC", "Left airflow", .airflow),
        Sensor("airflow-right", "TaRC", "Right airflow", .airflow),
        Sensor("airflow-pipe-1", "Th1H", "Heat pipe 1", .airflow),
        Sensor("airflow-pipe-2", "Th2H", "Heat pipe 2", .airflow),
        Sensor("airflow-ta0v", "TA0V", "Air sensor (TA0V)", .airflow),

        Sensor("other-memory", "TM0P", "Next to the memory", .other),
        Sensor("other-board", "Tm0P", "Logic board", .other),
        Sensor("other-chipset", "TPCD", "Chipset", .other),
        Sensor("other-wifi", "TW0P", "Next to the Wi-Fi card", .other),
        Sensor("other-thunderbolt-left", "TTLD", "Left Thunderbolt", .other),
        Sensor("other-thunderbolt-right", "TTRD", "Right Thunderbolt", .other),
        Sensor("other-palm-1", "Ts0P", "Palm rest 1", .other),
        Sensor("other-palm-2", "Ts1P", "Palm rest 2", .other),
        Sensor("other-ts0s", "Ts0S", "Case sensor (Ts0S)", .other),
        Sensor("other-ts1s", "Ts1S", "Case sensor (Ts1S)", .other),
        Sensor("other-ts2s", "Ts2S", "Case sensor (Ts2S)", .other),
        Sensor("other-th0f", "TH0F", "Storage sensor (TH0F)", .other),
        Sensor("other-th0x", "TH0X", "Storage sensor (TH0X)", .other),
        Sensor("other-th0a", "TH0a", "Storage sensor (TH0a)", .other),
        Sensor("other-th0b", "TH0b", "Storage sensor (TH0b)", .other),
        Sensor("other-th1a", "TH1a", "Storage sensor (TH1a)", .other),
        Sensor("other-th1b", "TH1b", "Storage sensor (TH1b)", .other),
        Sensor("other-tf0s", "TF0S", "Unknown sensor (TF0S)", .other)
    ]

    static let appleSilicon: [Sensor] = [
        battery,
        Sensor("battery-1", "TB1T", "Battery sensor 1", .battery),
        Sensor("battery-2", "TB2T", "Battery sensor 2", .battery),
        Sensor("airflow-left", "TaLP", "Left airflow", .airflow),
        Sensor("airflow-right", "TaRF", "Right airflow", .airflow),
        Sensor("other-wifi", "TW0P", "Next to the Wi-Fi card", .other),
        Sensor("other-palm-1", "Ts0P", "Palm rest 1", .other),
        Sensor("other-palm-2", "Ts1P", "Palm rest 2", .other),
        Sensor("other-th0a", "TH0a", "Storage sensor (TH0a)", .other),
        Sensor("other-th0b", "TH0b", "Storage sensor (TH0b)", .other)
    ]

    static func isReal(_ celsius: Double) -> Bool
    {
        celsius.isFinite && celsius > 0 && celsius <= 125
    }
}
