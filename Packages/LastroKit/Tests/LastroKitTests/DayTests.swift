import Foundation
import Testing
@testable import LastroKit

@Suite("Dias e dias úteis")
struct DayTests {
    @Test func idaEVolta() {
        for n in stride(from: -40_000, to: 60_000, by: 37) { #expect(Day(ordinal: n).ordinal == n) }
        #expect(Day(1970, 1, 1).ordinal == 0)
        #expect(Day(2026, 12, 21).weekday == 1)
    }

    @Test func mesesComFimCurto() {
        #expect(Day(2027, 1, 31).adding(months: 1) == Day(2027, 2, 28))
        #expect(Day(2026, 12, 29).adding(months: 1) == Day(2027, 1, 29))
    }

    @Test func valorEmQualquerFormato() {
        #expect(BRL.parseLoose("R$ 12,50")?.cents == 1250)
        #expect(BRL.parseLoose("12.5")?.cents == 1250)
        #expect(BRL.parseLoose("BRL 1,234.50")?.cents == 123_450)
        #expect(BRL.parseLoose("R$ 1.234")?.cents == 123_400)
        #expect(BRL.parseLoose("nada") == nil)
    }

    @Test func pascoaECarnaval() {
        #expect(BankCalendar.easter(2027) == Day(2027, 3, 28))
        #expect(BankCalendar.isHoliday(Day(2027, 2, 9)))
    }

    @Test func diaDePagamento() {
        #expect(BankCalendar.businessDayFromEnd(2, year: 2026, month: 12) == Day(2026, 12, 29))
        #expect(BankCalendar.businessDayFromEnd(2, year: 2026, month: 11) == Day(2026, 11, 27))
        #expect(BankCalendar.businessDay(1, year: 2027, month: 1) == Day(2027, 1, 4))
    }

    @Test func fusoDeSaoPaulo() {
        #expect(Day(date: Date(timeIntervalSince1970: 1_797_991_200)) == Day(2026, 12, 22))
        #expect(Pluggy.day("2026-12-22T02:30:00.000Z") == Day(2026, 12, 21))
        #expect(Pluggy.day("2026-12-21T00:00:00.000Z") == Day(2026, 12, 21))
    }
}
