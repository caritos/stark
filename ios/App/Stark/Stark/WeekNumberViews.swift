// ios/App/Stark/Stark/WeekNumberViews.swift
import SwiftUI
import StarkKit

/// A small grey week number, read by VoiceOver as "Week 29".
struct WeekNumberLabel: View {
    let number: Int

    var body: some View {
        Text("\(number)")
            .font(Fonts.mono(11))
            .foregroundStyle(Colors.textSecondary)
            .lineLimit(1)
            .accessibilityLabel("Week \(number)")
    }
}

/// The narrow column left of a month grid: one number per row of seven `days`, centred on the
/// day-number band at the top of the row.
struct WeekNumberGutter: View {
    static let width: CGFloat = 20

    let days: [GridDay]
    let rowHeight: CGFloat
    var numberHeight: CGFloat = 30

    var body: some View {
        VStack(spacing: 0) {
            ForEach(Array(stride(from: 0, to: days.count, by: 7)), id: \.self) { start in
                WeekNumberLabel(number: MonthGrid.weekNumber(of: Array(days[start..<start + 7])))
                    .frame(width: Self.width, height: numberHeight)
                    .frame(height: rowHeight, alignment: .top)
            }
        }
        .dynamicTypeSize(...DynamicTypeSize.xLarge)
    }
}
