import Foundation

let leftLimits = FanLimits(minimum: 1836, maximum: 5616)

@MainActor
func curveTests()
{
    let curve = FanCurve(startTemperature: 50, fullTemperature: 90)

    test("curve: minimum at and below the start, Apple's limit at and above the full end")
    {
        for temperature in [-40.0, 0, 49.9, 50]
        {
            expectEqual(curve.speed(at: temperature, limits: leftLimits), 1836, "\(temperature)")
        }
        for temperature in [90.0, 90.1, 125, 1e9]
        {
            expectEqual(curve.speed(at: temperature, limits: leftLimits), 5616, "\(temperature)")
        }
    }

    test("curve: a straight line between the ends, in steps of 10")
    {
        expectEqual(curve.speed(at: 70, limits: leftLimits), 3730)
        expectEqual(curve.speed(at: 60, limits: leftLimits), 2780)
        var last = 0.0
        for tenth in 0...1250
        {
            let speed = curve.speed(at: Double(tenth) / 10, limits: leftLimits)
            expect(speed >= last && speed >= 1836 && speed <= 5616, "at \(tenth)")
            last = speed
        }
    }

    test("curve: the first speed is simply the line, and it speeds up at once")
    {
        expectEqual(curve.next(after: nil, temperature: 70, seconds: 0, limits: leftLimits), 3730)
        expectEqual(curve.next(after: 1836, temperature: 90, seconds: 1, limits: leftLimits), 5616)
    }

    test("curve: a small dip changes nothing, a bigger one eases down slowly")
    {
        expectEqual(curve.next(after: 3730, temperature: 67.1, seconds: 1, limits: leftLimits), 3730)
        expectEqual(curve.next(after: 3730, temperature: 60, seconds: 1, limits: leftLimits), 3680)
        expectEqual(curve.next(after: 3730, temperature: 60, seconds: 0, limits: leftLimits), 3730)
    }

    test("curve: easing down settles 3 degrees above the line and stays there")
    {
        var speed = 5616.0
        for _ in 0..<200
        {
            speed = curve.next(after: speed, temperature: 60, seconds: 1, limits: leftLimits)
        }
        expectEqual(speed, curve.speed(at: 63, limits: leftLimits))
        for _ in 0..<200
        {
            speed = curve.next(after: speed, temperature: 40, seconds: 1, limits: leftLimits)
        }
        expectEqual(speed, 1836)
    }

    test("curve: a temperature that wobbles by 2 degrees does not make the fan hunt")
    {
        var speeds: Set<Double> = []
        var speed: Double?
        for round in 0..<60
        {
            speed = curve.next(after: speed, temperature: round % 2 == 0 ? 70 : 68, seconds: 1, limits: leftLimits)
            speeds.insert(speed!)
        }
        expectEqual(speeds, [3730])
    }

    test("curve: a long gap or a clock going backwards never makes a big jump down")
    {
        expectEqual(curve.next(after: 5616, temperature: 40, seconds: 9999, limits: leftLimits), 5366)
        expectEqual(curve.next(after: 5616, temperature: 40, seconds: -50, limits: leftLimits), 5616)
    }
}
