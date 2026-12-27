import Core
import Testing

struct CalculatorTests {
    @Test(arguments: [
        ("1+2*3", "7"), ("2*(3+4)", "14"), ("10-2-3", "5"), ("0.1 + 0.2", "0.3"), ("7/2", "3.5"), ("6×7", "42"), ("9÷3", "3"),
        ("-2^2", "-4"), ("2^3^2", "512"), ("2^-1", "0.5"), ("20%", "0.2"), ("200*10%", "20"), ("--3+1", "4"), ("10^20", "1e+20"),
    ])
    func sums(text: String, result: String) {
        #expect(calculate(text, decimalComma: false) == result)
    }

    @Test(arguments: ["", "42", "-5", "(3)", "1/0", "1+", "*2", "2*(3", "2)", "notes", "3 apples + 2", "1.2.3+1", "1,000*2"])
    func otherTextIsNoSum(text: String) {
        #expect(calculate(text, decimalComma: false) == nil)
    }

    @Test func aDecimalCommaComesBackInTheResult() {
        #expect(calculate("1,5*3", decimalComma: true) == "4,5")
        #expect(calculate("1.5*3", decimalComma: true) == "4.5")
    }

    @Test func veryDeepTextEnds() {
        #expect(calculate(String(repeating: "-", count: 100_000) + "1", decimalComma: false) == nil)
        #expect(calculate(String(repeating: "(", count: 100_000) + "1", decimalComma: false) == nil)
    }
}
