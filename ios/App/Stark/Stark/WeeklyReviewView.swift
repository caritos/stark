// ios/App/Stark/Stark/WeeklyReviewView.swift
import SwiftUI
import StarkKit

/// One Monday-Sunday week: what was done and what is still open. All the bucketing lives in
/// `WeeklyReview` (StarkKit); this view only pages between weeks and lays the result out. Opens on last week on a Monday, the current week otherwise.
///
/// Apple reminders come from the overlay's snapshot. While the review is open it registers the
/// reviewed week with the shared Apple fetch window (`.weeklyReview`; the overlay adds the reminder
/// lookback), so completions exist for weeks older than the agenda's window; released on close.
struct WeeklyReviewView: View {
    @Environment(AppleOverlayModel.self) private var overlay
    @Environment(ErrorCenter.self) private var errors
    @Environment(\.dismiss) private var dismiss
    @State private var weekStart: Date
    @State private var selectedItem: AgendaItem?
    /// The week whose fetch returned without covering it.
    @State private var failedWeek: Date?
    private let today: Date

    init(today: Date = Date()) {
        self.today = today
        _weekStart = State(initialValue: WeeklyReview.defaultWeekStart(today: today))
    }

    private var review: WeeklyReview {
        WeeklyReview.summary(weekStarting: weekStart, apple: overlay.snapshot, today: today)
    }

    /// Until the week's fetch lands there is nothing true to count.
    private var isLoaded: Bool {
        WeeklyReview.isLoaded(weekStarting: weekStart, fetched: overlay.fetchedRange)
    }

    var body: some View {
        NavigationStack {
            let review = review
            List {
                Section {
                    header(review)
                        .listRowBackground(Colors.background)
                        .listRowSeparator(.hidden)
                }
                if isLoaded {
                    section("Completed", items: review.completed, empty: "Nothing completed this week.")
                    section("Still open", items: review.open, empty: "Nothing left open.")
                }
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .background(Colors.background)
            // The main screen's error banner (`ErrorCenter`: a checkbox completion that failed to
            // commit, a plan read that failed) is covered by this sheet: show it here too.
            .safeAreaInset(edge: .top, spacing: 0) {
                if let error = errors.message {
                    SheetErrorBanner(text: error) { errors.dismiss() }
                        .padding(.horizontal, Spacing.md)
                        .padding(.vertical, Spacing.sm)
                        .background(Colors.background)
                }
            }
            .navigationTitle("Weekly Review")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                SquareToolbarButton(systemImage: "xmark", label: "Close", placement: .cancellationAction) { dismiss() }
                // Plain text of the week (issue #111), for pasting into a note or another tool.
                ToolbarItem(placement: .primaryAction) {
                    ShareLink(item: review.shareText()) {
                        Image(systemName: "square.and.arrow.up")
                            .font(.system(size: 17, weight: .semibold))
                            .foregroundStyle(Colors.text)
                            .frame(width: 40, height: 40)
                    }
                    .accessibilityLabel("Share weekly review")
                    .disabled(!isLoaded)
                }
            }
            .sheet(item: $selectedItem) { item in AgendaItemDetailSheet(item: item) }
        }
        .tint(Colors.accent)
        .task(id: weekStart) {
            failedWeek = nil
            await overlay.reload(for: .weeklyReview, display: WeeklyReview.range(forWeekStarting: weekStart),
                                 today: today)
            if !Task.isCancelled, !isLoaded { failedWeek = weekStart }
        }
        .onDisappear {
            Task { await overlay.reload(for: .weeklyReview, display: nil, today: Date()) }
        }
    }

    private func header(_ review: WeeklyReview) -> some View {
        VStack(alignment: .leading, spacing: Spacing.xs) {
            HStack {
                pagingButton("chevron.left", label: "Previous week") {
                    weekStart = WeeklyReview.weekStart(before: weekStart)
                }
                Spacer()
                Text(rangeLabel(review))
                    .font(Fonts.mono(15, weight: .semibold))
                    .foregroundStyle(Colors.text)
                Spacer()
                pagingButton("chevron.right", label: "Next week") {
                    weekStart = WeeklyReview.weekStart(after: weekStart)
                }
            }
            Text(isLoaded ? review.countsLabel : failedWeek == weekStart ? "Couldn't load this week." : "Loading…")
                .font(Fonts.mono(13))
                .foregroundStyle(Colors.accent)
        }
        .accessibilityElement(children: .contain)
    }

    private func pagingButton(_ systemImage: String, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(Colors.text)
                .frame(width: 44, height: 44)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }

    @ViewBuilder
    private func section(_ title: String, items: [AgendaItem], empty: String) -> some View {
        Section {
            if items.isEmpty {
                Text(empty)
                    .font(Fonts.mono(12))
                    .foregroundStyle(Colors.textSecondary)
                    .listRowBackground(Colors.background)
                    .listRowSeparatorTint(Colors.separator)
            } else {
                ForEach(items) { item in
                    Button {
                        selectedItem = item
                    } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(AgendaFormat.shortDate(item.occurrence))
                                .font(Fonts.mono(11))
                                .foregroundStyle(Colors.textSecondary)
                            AgendaRowView(item: item)
                        }
                    }
                    .buttonStyle(.plain)
                    .listRowSeparatorTint(Colors.separator)
                    .listRowBackground(Colors.background)
                }
            }
        } header: {
            Text(title.uppercased())
                .font(Fonts.mono(11))
                .tracking(2)
                .foregroundStyle(Colors.textSecondary)
        }
    }

    private func rangeLabel(_ review: WeeklyReview) -> String {
        let formatter = DateFormatter()
        formatter.setLocalizedDateFormatFromTemplate("MMMd")
        let last = Calendar(identifier: .gregorian).startOfDay(for: review.range.upperBound)
        return "\(formatter.string(from: review.weekStart)) – \(formatter.string(from: last))"
    }
}
