import XCTest
@testable import FitLog

/// Phase 5.4 slice 3a — wrist temperature shown in the user's own unit (CLAUDE.md rule #4: temperatures are stored and
/// computed in °C and converted only at the view layer). `ReadinessFormat.text` converts the engine's °C reading ONCE,
/// with `UnitTemperature(forLocale:usage: .person)` for the INJECTED locale, to one decimal, and formats it in the unit
/// it converted to. Every locale is injected, so no result depends on the simulator's own region.
@MainActor
final class ReadinessFormatTests: XCTestCase {

    private func temperature(_ celsius: Double, _ localeID: String) -> String {
        ReadinessFormat.text(for: .wristTemperature, value: celsius, locale: Locale(identifier: localeID))
    }

    /// °C where the locale uses Celsius, °F where it uses Fahrenheit — including a locale whose Temperature setting
    /// overrides its region (`@mu=`), as the user's Temperature setting does. Both units in one test, so a formatter
    /// that ignored the injected locale fails it whatever the simulator's region.
    func testWristTemperature_followsTheInjectedLocale_celsiusAndFahrenheit() {
        XCTAssertEqual(temperature(36.0, "en_GB"), "36.0°C")
        XCTAssertEqual(temperature(36.0, "de_DE"), "36.0°C")
        XCTAssertEqual(temperature(36.0, "en_US"), "96.8°F")
        XCTAssertEqual(temperature(36.0, "en_GB@mu=fahrenhe"), "96.8°F", "a Fahrenheit setting in a Celsius region")
        XCTAssertEqual(temperature(36.0, "en_US@mu=celsius"), "36.0°C", "a Celsius setting in a Fahrenheit region")
    }

    /// One decimal, in either unit, rounded to the nearest tenth.
    func testWristTemperature_oneDecimal_inEitherUnit() {
        XCTAssertEqual(temperature(34.84, "en_GB"), "34.8°C")
        XCTAssertEqual(temperature(34.86, "en_GB"), "34.9°C")
        XCTAssertEqual(temperature(34.0, "en_GB"), "34.0°C", "a whole number keeps its decimal")
        XCTAssertEqual(temperature(34.8, "en_US"), "94.6°F")     // 94.64
        XCTAssertEqual(temperature(35.0, "en_US"), "95.0°F")
    }

    /// The °C reading is converted ONCE: converting the °F figure again would give 206.2°F for 36 °C and 89.6°F for 0 °C.
    func testWristTemperature_convertedOnce_neverTwice() {
        XCTAssertEqual(temperature(36.0, "en_US"), "96.8°F")
        XCTAssertEqual(temperature(0.0, "en_US"), "32.0°F")
        XCTAssertEqual(temperature(0.0, "en_GB"), "0.0°C", "Celsius is not converted at all")
    }

    /// The locale changes only the temperature: every other signal reads the same in a Fahrenheit locale.
    func testOtherSignals_unchangedByTheLocale() {
        let us = Locale(identifier: "en_US")
        let gb = Locale(identifier: "en_GB")
        for (signal, value) in [(ReadinessSignal.sleep, 7.5), (.hrv, 54), (.restingHeartRate, 55), (.bloodOxygen, 97),
                                (.respiratoryRate, 14.2), (.exerciseTime, 34)] {
            XCTAssertEqual(ReadinessFormat.text(for: signal, value: value, locale: us),
                           ReadinessFormat.text(for: signal, value: value, locale: gb), "\(signal)")
        }
    }
}
