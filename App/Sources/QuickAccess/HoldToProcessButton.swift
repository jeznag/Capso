// App/Sources/QuickAccess/HoldToProcessButton.swift
import AppKit
import SwiftUI
import SharedKit

/// Marks a capture processed only after a long press (`HoldToConfirm.markProcessedDuration`), with a ring that fills while held.
/// Releasing early cancels. Return held with keyboard focus works the same way;
/// VoiceOver, which cannot hold, confirms by activating twice.
struct HoldToProcessButton: View {
    let onConfirmed: () -> Void

    @State private var hold = HoldToConfirm()
    @State private var completionTask: Task<Void, Never>?
    @State private var assistiveConfirmation = RepeatToConfirm()
    @State private var isHovering = false
    @FocusState private var isFocused: Bool

    /// Not Space: on a card, Space enlarges the screenshot.
    private static let holdKeys: Set<KeyEquivalent> = [.return]

    var body: some View {
        TimelineView(.animation(paused: !hold.isPressing)) { context in
            HoldProgressRing(
                progress: hold.progress(at: context.date),
                isPressing: hold.isPressing,
                isHighlighted: isHovering || isFocused,
                isFocused: isFocused
            )
        }
        .contentShape(Circle())
        .gesture(
            DragGesture(minimumDistance: 0)
                .onChanged { _ in beginHold() }
                .onEnded { _ in endHold() }
        )
        .onHover { isHovering = $0 }
        .focusable()
        .focused($isFocused)
        .onKeyPress(keys: Self.holdKeys, phases: [.down, .repeat, .up]) { press in
            if press.phase == .up {
                endHold()
            } else {
                beginHold()
            }
            return .handled
        }
        .onChange(of: isFocused) { _, focused in
            if !focused { cancelHold() }
        }
        .onDisappear { cancelHold() }
        .help(Text("Hold for \(hold.requiredDuration, format: .number) seconds to mark as processed"))
        .accessibilityElement()
        .accessibilityAddTraits(.isButton)
        .accessibilityLabel(Text("Mark as Processed"))
        .accessibilityHint(Text("Press and hold for \(hold.requiredDuration, format: .number) seconds. With VoiceOver, activate twice."))
        .accessibilityAction { activateFromAssistiveTechnology() }
    }

    private func beginHold() {
        guard !hold.isPressing else { return }
        let startedAt = Date.now
        hold.press(at: startedAt)
        let duration = hold.requiredDuration
        completionTask = Task { @MainActor in
            try? await Task.sleep(for: .seconds(duration))
            // Compare the press, not the wall clock: the sleep's clock and `Date` can disagree by a hair.
            guard !Task.isCancelled, hold.pressStartedAt == startedAt else { return }
            hold.cancel()
            onConfirmed()
        }
    }

    private func endHold() {
        completionTask?.cancel()
        completionTask = nil
        if hold.release(at: .now) {
            onConfirmed()
        }
    }

    private func cancelHold() {
        completionTask?.cancel()
        completionTask = nil
        hold.cancel()
    }

    private func activateFromAssistiveTechnology() {
        if assistiveConfirmation.activate(at: .now) {
            onConfirmed()
            return
        }
        announce(String(localized: "Activate again to mark this screenshot as processed"))
    }

    private func announce(_ message: String) {
        NSAccessibility.post(
            element: NSApp as Any,
            notification: .announcementRequested,
            userInfo: [
                .announcement: message,
                .priority: NSAccessibilityPriorityLevel.high.rawValue,
            ]
        )
    }
}

/// The button face: a check mark inside a ring that fills as the hold progresses.
struct HoldProgressRing: View {
    let progress: Double
    let isPressing: Bool
    let isHighlighted: Bool
    let isFocused: Bool

    private static let diameter: CGFloat = 24
    private static let ringWidth: CGFloat = 2.5
    private static let focusRingWidth: CGFloat = 2
    private static let focusRingInset: CGFloat = -2

    var body: some View {
        ZStack {
            Circle()
                .fill(.regularMaterial)
            Circle()
                .stroke(Color.primary.opacity(0.10), lineWidth: 0.5)
            Circle()
                .trim(from: 0, to: progress)
                .stroke(Color.green, style: StrokeStyle(lineWidth: Self.ringWidth, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .padding(Self.ringWidth / 2)
            Image(systemName: "checkmark")
                .font(.system(size: 10, weight: .bold))
                .foregroundStyle(isPressing ? Color.green : Color.primary.opacity(isHighlighted ? 0.96 : 0.78))
        }
        .frame(width: Self.diameter, height: Self.diameter)
        .overlay(
            Circle()
                .stroke(Color.accentColor, lineWidth: isFocused ? Self.focusRingWidth : 0)
                .padding(Self.focusRingInset)
        )
    }
}
