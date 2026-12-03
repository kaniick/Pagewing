import LocalAuthentication
import SwiftUI

/// The PIN pad in front of the parent area.
struct ParentGateView: View {
    enum Mode { case create, verify, change }

    @Environment(\.dismiss) private var dismiss
    let mode: Mode
    let onSuccess: () -> Void

    @State private var entry = ""
    @State private var firstEntry: String?
    @State private var verifiedOld = false
    @State private var error: String?
    @State private var failures = 0
    @State private var lockedUntil: Date?
    @State private var shake = 0

    private let length = 4

    private var prompt: String {
        switch mode {
        case .create: firstEntry == nil ? "Create a 4-digit parent PIN" : "Enter the PIN again"
        case .verify: "Enter your parent PIN"
        case .change: !verifiedOld ? "Enter your current PIN" : (firstEntry == nil ? "Choose a new PIN" : "Enter the new PIN again")
        }
    }

    var body: some View {
        VStack(spacing: 26) {
            HStack {
                Spacer()
                Button("Cancel") { dismiss() }
            }
            .padding(.horizontal)
            Image(systemName: "lock.shield.fill").font(.system(size: 54)).foregroundStyle(Theme.accent)
            Text(prompt).font(.system(.title2, design: .rounded, weight: .bold))
            if mode == .create && firstEntry == nil {
                Text("Kids can’t open the parent area without it. Rewards, settings and stories stay protected.")
                    .font(.system(.callout, design: .rounded))
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 30)
            }
            HStack(spacing: 18) {
                ForEach(0..<length, id: \.self) { i in
                    Circle()
                        .fill(i < entry.count ? Theme.accent : Color.secondary.opacity(0.25))
                        .frame(width: 18, height: 18)
                }
            }
            .modifier(Shake(amount: CGFloat(shake)))
            Text(error ?? " ").font(.system(.callout, design: .rounded)).foregroundStyle(Theme.coral)
            keypad
            if mode == .verify {
                Button("Forgot PIN? Use Face ID or device passcode") { deviceOwnerUnlock() }
                    .font(.system(.footnote, design: .rounded))
            }
            Spacer(minLength: 0)
        }
        .padding(.top)
        .frame(maxWidth: 420)
        .interactiveDismissDisabled(mode == .create)
    }

    private var keypad: some View {
        let keys = ["1", "2", "3", "4", "5", "6", "7", "8", "9", "", "0", "⌫"]
        return LazyVGrid(columns: Array(repeating: GridItem(.fixed(84), spacing: 18), count: 3), spacing: 14) {
            ForEach(keys, id: \.self) { key in
                if key.isEmpty {
                    Color.clear.frame(width: 76, height: 76)
                } else {
                    Button { tap(key) } label: {
                        Text(key)
                            .font(.system(size: 30, weight: .semibold, design: .rounded))
                            .frame(width: 76, height: 76)
                            .background(Circle().fill(Color(.secondarySystemBackground)))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(key == "⌫" ? "Delete" : key)
                }
            }
        }
        .disabled(isLocked)
    }

    private var isLocked: Bool {
        if let lockedUntil, lockedUntil > Date() { return true }
        return false
    }

    private func tap(_ key: String) {
        error = nil
        if key == "⌫" {
            if !entry.isEmpty { entry.removeLast() }
            return
        }
        guard entry.count < length else { return }
        entry.append(key)
        if entry.count == length { submit() }
    }

    private func submit() {
        let pin = entry
        entry = ""
        switch mode {
        case .verify:
            check(pin) { onSuccess() }
        case .create:
            confirmNew(pin)
        case .change:
            if !verifiedOld {
                check(pin) { verifiedOld = true }
            } else {
                confirmNew(pin)
            }
        }
    }

    private func check(_ pin: String, then success: () -> Void) {
        if ParentPIN.verify(pin) {
            failures = 0
            success()
        } else {
            failures += 1
            withAnimation { shake += 1 }
            if failures >= 5 {
                lockedUntil = Date().addingTimeInterval(60)
                error = "Too many tries. Wait a minute."
                Task { @MainActor in
                    try? await Task.sleep(for: .seconds(60))
                    lockedUntil = nil
                    error = nil
                }
            } else {
                error = "That PIN isn’t right."
            }
        }
    }

    private func confirmNew(_ pin: String) {
        if let first = firstEntry {
            if first == pin {
                ParentPIN.set(pin)
                onSuccess()
            } else {
                firstEntry = nil
                error = "The PINs didn’t match. Try again."
                withAnimation { shake += 1 }
            }
        } else {
            firstEntry = pin
        }
    }

    private func deviceOwnerUnlock() {
        let context = LAContext()
        var err: NSError?
        guard context.canEvaluatePolicy(.deviceOwnerAuthentication, error: &err) else {
            error = "This device has no passcode set."
            return
        }
        context.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: "Open the Pagewing parent area") { ok, _ in
            Task { @MainActor in
                if ok { onSuccess() }
            }
        }
    }
}
