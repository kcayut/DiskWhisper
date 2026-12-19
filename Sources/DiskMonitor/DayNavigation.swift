import SwiftUI
import DiskCore

struct DayRange {
    let calendar: Calendar
    let today: Date
    let earliest: Date

    init(now: Date = Date(), calendar: Calendar = .current) {
        self.calendar = calendar
        today = calendar.startOfDay(for: now)
        earliest = calendar.date(byAdding: .day, value: -89, to: today)!
    }

    func move(_ day: Date, by offset: Int) -> Date? {
        guard let candidate = calendar.date(byAdding: .day, value: offset, to: calendar.startOfDay(for: day)),
              (earliest...today).contains(candidate) else { return nil }
        return candidate
    }

    func month(_ date: Date, offset: Int = 0) -> Date? {
        guard let start = calendar.dateInterval(of: .month, for: date)?.start,
              let next = calendar.date(byAdding: .month, value: offset, to: start),
              let span = calendar.dateInterval(of: .month, for: next),
              span.end > earliest, span.start <= today else { return nil }
        return next
    }

    func cells(for month: Date) -> [Date?] {
        guard let start = calendar.dateInterval(of: .month, for: month)?.start,
              let days = calendar.range(of: .day, in: .month, for: start) else { return [] }
        let blanks = (calendar.component(.weekday, from: start) - calendar.firstWeekday + 7) % 7
        return (0..<42).map { index in
            guard days.contains(index - blanks + 1) else { return nil }
            return calendar.date(byAdding: .day, value: index - blanks, to: start)
        }
    }
}

struct CalendarGrid: View {
    @Environment(\.appLanguage) private var tr
    let selected: Date
    let range: DayRange
    let recorded: Set<Date>
    let choose: (Date) -> Void
    @State private var visibleMonth: Date
    @State private var hover: Date?

    init(selected: Date, range: DayRange, recorded: Set<Date>, choose: @escaping (Date) -> Void) {
        self.range = range
        self.selected = range.calendar.startOfDay(for: selected)
        self.recorded = recorded
        self.choose = choose
        _visibleMonth = State(initialValue: range.month(selected) ?? range.today)
    }

    var body: some View {
        let calendar = range.calendar
        let symbols = tr.locale.calendar.shortWeekdaySymbols
        let cells = range.cells(for: visibleMonth)
        VStack(spacing: 10) {
            HStack {
                Text(visibleMonth.formatted(.dateTime.locale(tr.locale).year().month(.wide))).font(.headline)
                Spacer()
                monthButton(-1)
                monthButton(1)
            }
            Grid(horizontalSpacing: 6, verticalSpacing: 4) {
                GridRow {
                    ForEach(0..<7, id: \.self) { i in
                        let weekday = (calendar.firstWeekday - 1 + i) % 7
                        Text(symbols[weekday])
                            .font(.callout).foregroundStyle(.secondary).frame(width: 36, height: 20)
                    }
                }
                ForEach(0..<6, id: \.self) { row in
                    GridRow {
                        ForEach(0..<7, id: \.self) { column in
                            let i = row * 7 + column
                            if cells.indices.contains(i), let date = cells[i] { dayButton(date) }
                            else { Color.clear.frame(width: 36, height: 34).accessibilityHidden(true) }
                        }
                    }
                }
            }
            Divider()
            HStack {
                Circle().fill(sea).frame(width: 6, height: 6)
                Text(tr("有紀錄")).foregroundStyle(.secondary).font(.callout)
                Spacer()
                Button(tr("昨天")) { if let day = range.move(range.today, by: -1) { choose(day) } }
                Button(tr("今天")) { choose(range.today) }
            }
        }
        .padding(16).frame(width: 320)
    }

    private func monthButton(_ delta: Int) -> some View {
        let next = range.month(visibleMonth, offset: delta)
        return Button {
            if let next { visibleMonth = next }
        } label: {
            Image(systemName: delta < 0 ? "chevron.left" : "chevron.right").frame(width: 18, height: 20)
        }
        .disabled(next == nil)
        .accessibilityLabel(delta < 0 ? tr("上個月") : tr("下個月"))
    }

    private func dayButton(_ date: Date) -> some View {
        let highlighted = selected == date
        let hasData = recorded.contains(date)
        let enabled = range.move(date, by: 0) != nil
        return Button { choose(date) } label: {
            Text("\(range.calendar.component(.day, from: date))")
                .font(.system(size: 14, weight: highlighted || date == range.today ? .semibold : .regular))
                .foregroundStyle(highlighted ? Color.white : enabled ? Color.primary : Color.secondary.opacity(0.5))
                .frame(width: 36, height: 34)
                .background(highlighted ? Color.accentColor : hover == date && enabled ? Color.primary.opacity(0.1) : Color.clear,
                            in: RoundedRectangle(cornerRadius: 9))
                .overlay {
                    if date == range.today && !highlighted {
                        RoundedRectangle(cornerRadius: 9).stroke(Color.accentColor)
                    }
                }
                .overlay(alignment: .bottom) {
                    if hasData && enabled { Circle().fill(highlighted ? Color.white : sea).frame(width: 5, height: 5).padding(.bottom, 2) }
                }
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain).disabled(!enabled)
        .onHover { entered in hover = entered ? date : nil }
        .accessibilityLabel(date.formatted(Date.FormatStyle(date: .complete, time: .omitted, locale: tr.locale)) + (hasData ? tr("，有紀錄") : ""))
        .accessibilityAddTraits(highlighted ? .isSelected : [])
    }
}

struct CalendarButton: View {
    private var tr: AppLanguage { model.language }
    @ObservedObject var model: Model
    let selected: Date
    var includesWeekday = true
    let choose: (Date) -> Void
    @State private var open = false
    @State private var recorded: Set<Date> = []

    var body: some View {
        Button {
            open.toggle()
        } label: {
            HStack(spacing: 6) {
                Image(systemName: "calendar")
                Text(includesWeekday ? selected.formatted(.dateTime.locale(tr.locale).year().month(.defaultDigits).day().weekday(.abbreviated))
                                     : selected.formatted(Date.FormatStyle(date: .numeric, time: .omitted, locale: tr.locale)))
                    .monospacedDigit()
                Image(systemName: "chevron.down").font(.caption)
            }
        }
        .help(tr("開啟月曆選擇日期"))
        .popover(isPresented: $open, arrowEdge: .bottom) {
            CalendarGrid(selected: selected, range: DayRange(), recorded: recorded) { date in
                open = false
                choose(date)
            }
            .task(id: model.historyDirectory) {
                let dates = await model.recordedDates()
                if !Task.isCancelled { recorded = dates }
            }
        }
    }
}

struct DayNavigation: View {
    private var tr: AppLanguage { model.language }
    @ObservedObject var model: Model
    let selected: Date
    var body: some View {
        let range = DayRange()
        let previous = range.move(selected, by: -1)
        let next = range.move(selected, by: 1)
        HStack(spacing: 6) {
            Button { if let previous { model.day = previous } } label: {
                Image(systemName: "chevron.left").frame(width: 12, height: 18)
            }
            .disabled(previous == nil).help(tr("前一天 ⌘[")).accessibilityLabel(tr("前一天"))
            .keyboardShortcut("[", modifiers: .command)
            CalendarButton(model: model, selected: selected) { model.day = $0 }
            Button { if let next { model.day = next } } label: {
                Image(systemName: "chevron.right").frame(width: 12, height: 18)
            }
            .disabled(next == nil).help(tr("後一天 ⌘]")).accessibilityLabel(tr("後一天"))
            .keyboardShortcut("]", modifiers: .command)
            Button(tr("昨天")) { model.day = range.move(range.today, by: -1) }
            Button(tr("今天")) { model.day = range.today }
                .disabled(range.calendar.isDate(selected, inSameDayAs: range.today))
        }.fixedSize()
    }
}
