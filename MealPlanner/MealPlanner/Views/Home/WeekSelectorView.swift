import SwiftUI

struct WeekSelectorView: View {
    let currentWeekStart: Date
    let onPrevious: () -> Void
    let onNext: () -> Void
    let onToday: () -> Void

    private var weekEnd: Date {
        Calendar.current.date(byAdding: .day, value: 6, to: currentWeekStart) ?? currentWeekStart
    }

    private var isCurrentWeek: Bool {
        Calendar.current.isDate(currentWeekStart, equalTo: Date().startOfWeek, toGranularity: .weekOfYear)
    }

    var body: some View {
        HStack(spacing: MPSpacing.md) {
            Button(action: onPrevious) {
                Image(systemName: "chevron.left")
                    .font(.title2)
                    .foregroundStyle(Color.mpPrimary)
                    .frame(width: 44, height: 44)
            }

            VStack(spacing: 2) {
                Text(weekRangeText)
                    .font(.mpHeadline)
                    .foregroundStyle(Color.mpTextPrimary)

                if !isCurrentWeek {
                    Button("Go to Today", action: onToday)
                        .font(.mpCaption)
                        .foregroundStyle(Color.mpPrimary)
                }
            }
            .frame(maxWidth: .infinity)

            Button(action: onNext) {
                Image(systemName: "chevron.right")
                    .font(.title2)
                    .foregroundStyle(Color.mpPrimary)
                    .frame(width: 44, height: 44)
            }
        }
        .padding(.horizontal)
        .padding(.vertical, MPSpacing.md)
        .background(Color.mpSurface)
    }

    private var weekRangeText: String {
        let formatter = DateFormatter()

        if Calendar.current.isDate(currentWeekStart, equalTo: weekEnd, toGranularity: .month) {
            formatter.dateFormat = "MMM d"
            let start = formatter.string(from: currentWeekStart)
            formatter.dateFormat = "d, yyyy"
            let end = formatter.string(from: weekEnd)
            return "\(start) - \(end)"
        } else {
            formatter.dateFormat = "MMM d"
            let start = formatter.string(from: currentWeekStart)
            formatter.dateFormat = "MMM d, yyyy"
            let end = formatter.string(from: weekEnd)
            return "\(start) - \(end)"
        }
    }
}

#Preview {
    VStack {
        WeekSelectorView(
            currentWeekStart: Date().startOfWeek,
            onPrevious: {},
            onNext: {},
            onToday: {}
        )

        WeekSelectorView(
            currentWeekStart: Calendar.current.date(byAdding: .day, value: -7, to: Date().startOfWeek)!,
            onPrevious: {},
            onNext: {},
            onToday: {}
        )
    }
}
