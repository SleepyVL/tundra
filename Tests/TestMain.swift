import Foundation

@MainActor
enum TestRun
{
    static var passed = 0
    static var failed = 0
    static var failures: [String] = []
}

@MainActor
func expect(_ condition: @autoclosure () -> Bool, _ message: String = "", line: Int = #line,
            file: String = #fileID)
{
    if !condition()
    {
        TestRun.failures.append("\(file):\(line) \(message)")
    }
}

@MainActor
func expectEqual<T: Equatable>(_ actual: T, _ expected: T, _ message: String = "", line: Int = #line,
                               file: String = #fileID)
{
    if actual != expected
    {
        TestRun.failures.append("\(file):\(line) \(message)\n      got:      \(actual)\n      expected: \(expected)")
    }
}

@MainActor
func test(_ name: String, _ body: () throws -> Void)
{
    do
    {
        try body()
    }
    catch
    {
        TestRun.failures.append("threw \(error)")
    }

    if TestRun.failures.isEmpty
    {
        TestRun.passed += 1
        print("PASS  \(name)")
    }
    else
    {
        TestRun.failed += 1
        print("FAIL  \(name)")
        for failure in TestRun.failures
        {
            print("      \(failure)")
        }
    }
    TestRun.failures = []
}

@main
enum TestMain
{
    @MainActor
    static func main()
    {
        signal(SIGPIPE, SIG_IGN)
        curveTests()
        settingsTests()
        messageTests()
        ruleTests()
        heatTests()
        smcTests()
        macTests()
        holdTests()
        giveBackTests()
        discoveryTests()
        compatibilityTests()
        optionTests()
        appTests()
        releaseTests()
        updateRuleTests()
        updaterTests()
        if CommandLine.arguments.count > 1
        {
            helperTests(helper: CommandLine.arguments[1])
        }
        else
        {
            TestRun.failed += 1
            print("FAIL  no helper was given, so the tests that start one did not run")
        }

        print()
        print("\(TestRun.passed) passed, \(TestRun.failed) failed")
        exit(TestRun.failed == 0 ? 0 : 1)
    }
}
