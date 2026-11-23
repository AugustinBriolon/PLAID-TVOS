import Foundation
import Testing
@testable import Plaid

struct PlanPricingTests {
    @Test func yearlySavingIsAgainstTwelveMonths() {
        #expect(PlanPricing.savingPercent(monthly: Decimal(string: "3.99")!, yearly: Decimal(string: "29.99")!) == 37)
        #expect(PlanPricing.savingPercent(monthly: Decimal(string: "7.99")!, yearly: Decimal(string: "59.99")!) == 37)
        #expect(PlanPricing.savingPercent(monthly: 5, yearly: 60) == nil)
        #expect(PlanPricing.savingPercent(monthly: 0, yearly: 10) == nil)
    }
}
