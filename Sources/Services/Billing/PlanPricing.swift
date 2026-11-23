import Foundation

/// Price arithmetic shared by both apps' pricing pages (ADR 0050).
public enum PlanPricing {
    /// How much a yearly price saves over twelve monthly payments, in whole percent, or nil when it saves nothing.
    public static func savingPercent(monthly: Decimal, yearly: Decimal) -> Int? {
        let twelve = NSDecimalNumber(decimal: monthly * 12).doubleValue
        guard twelve > 0 else { return nil }
        let saving = Int(((1 - NSDecimalNumber(decimal: yearly).doubleValue / twelve) * 100).rounded())
        return saving > 0 ? saving : nil
    }
}
