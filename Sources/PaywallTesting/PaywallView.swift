import SwiftUI

public enum PaywallResult: Equatable, Sendable {
    case bought(Sale)
    /// What this person already owned.
    case restored(Set<String>)
    /// Waiting for a parent or the bank. Unlock it when `Transaction.updates` says so.
    case pending
    case closed
    /// This version of the test shows no paywall here.
    case hidden
}

public extension View {
    /// Shows this install's version of a paywall.
    ///
    ///     .paywall("upgrade", isPresented: $showing, default: Paywall(title: "Go Pro", products: ["pro_year", "pro_month"])) { result in }
    func paywall(
        _ placement: String, isPresented: Binding<Bool>, default own: Paywall, onFinish: @escaping (PaywallResult) -> Void
    ) -> some View {
        modifier(PaywallSheet(placement: placement, isPresented: isPresented, own: own, onFinish: onFinish))
    }
}

private struct PaywallSheet: ViewModifier {
    let placement: String
    @Binding var isPresented: Bool
    let own: Paywall
    let onFinish: (PaywallResult) -> Void
    @State private var offer: Offer?
    @State private var result = PaywallResult.closed

    func body(content: Content) -> some View {
        content
            .onAppear { if isPresented { open() } }
            .onChange(of: isPresented) { if $0 { open() } else { offer = nil } }
            .sheet(isPresented: Binding(get: { offer != nil }, set: { if !$0 { offer = nil } }), onDismiss: {
                isPresented = false
                onFinish(result)
            }) {
                if let offer {
                    PaywallView(offer) {
                        result = $0
                        self.offer = nil
                    }
                }
            }
    }

    private func open() {
        let offer = Paywalls.shared.offer(placement, default: own)
        result = .closed
        if offer.paywall.show {
            self.offer = offer
        } else {
            Paywalls.shared.seen(offer)
            isPresented = false
            onFinish(.hidden)
        }
    }
}

/// The paywall itself, to put in a screen of your own.
public struct PaywallView: View {
    private let offer: Offer
    private let onFinish: (PaywallResult) -> Void
    private var paywall: Paywall { offer.paywall }

    @State private var plans: [Plan] = []
    @State private var selected: String?
    @State private var loading = true
    @State private var busy = false
    @State private var allPlans = false
    @State private var canClose = false
    @State private var problem: String?

    public init(_ offer: Offer, onFinish: @escaping (PaywallResult) -> Void) {
        self.offer = offer
        self.onFinish = onFinish
    }

    public var body: some View {
        ScrollView {
            VStack(spacing: 24) {
                if let image = paywall.image { Picture(name: image) }
                VStack(spacing: 24) {
                    words
                    if loading {
                        ProgressView().frame(maxWidth: .infinity, minHeight: 120)
                    } else if plans.isEmpty {
                        unavailable
                    } else {
                        offers
                    }
                }
                .padding(.horizontal, 20)
            }
            .padding(.top, paywall.image == nil ? 36 : 0)
            .padding(.bottom, 16)
            .frame(maxWidth: 520)
            .frame(maxWidth: .infinity)
        }
        .safeAreaInset(edge: .bottom, spacing: 0) { foot }
        .tint(accent)
        .interactiveDismissDisabled(!canClose || busy)
        .task { await begin() }
        .alert("That didn't work", isPresented: Binding(get: { problem != nil }, set: { if !$0 { problem = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(problem ?? "")
        }
    }

    // MARK: Parts

    private var accent: Color { paywall.accent.flatMap(Color.init(hex:)) ?? .accentColor }
    private var plan: Plan? { plans.first { $0.id == selected } }

    private var words: some View {
        VStack(spacing: 18) {
            VStack(spacing: 8) {
                Text(paywall.title).font(.largeTitle.bold()).accessibilityAddTraits(.isHeader)
                if let subtitle = paywall.subtitle { Text(subtitle).font(.title3).foregroundStyle(.secondary) }
            }
            .multilineTextAlignment(.center)
            if !paywall.features.isEmpty {
                VStack(alignment: .leading, spacing: 12) {
                    ForEach(Array(paywall.features.enumerated()), id: \.offset) { _, feature in
                        Label {
                            Text(feature)
                        } icon: {
                            Image(systemName: "checkmark").fontWeight(.bold).foregroundStyle(accent)
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    @ViewBuilder private var offers: some View {
        switch paywall.layout {
        case .compare where plans.count > 1 && plans.count < 4:
            HStack(alignment: .top, spacing: 10) { ForEach(plans) { row($0, tall: true) } }
                .fixedSize(horizontal: false, vertical: true)
        case .single where !allPlans && plans.count > 1:
            VStack(spacing: 14) {
                if let plan { row(plan) }
                Button("See all plans") { withAnimation { allPlans = true } }
            }
        case .list, .compare, .single:
            VStack(spacing: 10) { ForEach(plans) { row($0) } }
        }
    }

    private func row(_ plan: Plan, tall: Bool = false) -> some View {
        PlanRow(plan: plan, badge: paywall.badges[plan.id], selected: plan.id == selected, tall: tall, only: plans.count == 1, accent: accent) {
            guard selected != plan.id else { return }
            selected = plan.id
            Paywalls.shared.track("paywall_plan_selected", labels(plan.id))
        }
    }

    private var unavailable: some View {
        VStack(spacing: 12) {
            Text("The App Store isn't answering.").foregroundStyle(.secondary)
            Button("Try again") { Task { await load() } }
        }
        .frame(maxWidth: .infinity, minHeight: 120)
    }

    private var foot: some View {
        VStack(spacing: 10) {
            if let plan {
                Text(plan.terms).font(.footnote).foregroundStyle(.secondary).multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Button { Task { await buy() } } label: {
                ZStack {
                    Text(paywall.button).font(.headline).opacity(busy ? 0 : 1)
                    if busy { ProgressView().tint(.white) }
                }
                .foregroundStyle(accent.isLight ? Color.black : .white)
                .frame(maxWidth: .infinity, minHeight: 52)
                .background(accent, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            }
            .buttonStyle(.plain)
            .disabled(plan == nil || busy)
            .opacity(plan == nil ? 0.4 : 1)
            Button(paywall.close) { finish(.closed) }
                .frame(minHeight: 32)
                .disabled(!canClose || busy)
            HStack(spacing: 18) {
                Button("Restore purchases") { Task { await restore() } }.disabled(busy)
                if let url = paywall.terms { Link("Terms", destination: url) }
                if let url = paywall.privacy { Link("Privacy", destination: url) }
            }
            .font(.footnote).tint(.secondary)
        }
        .padding(.horizontal, 20).padding(.vertical, 12)
        .frame(maxWidth: 520).frame(maxWidth: .infinity)
        .background(.bar)
    }

    // MARK: Doing it

    private func labels(_ product: String) -> [String: Any] { offer.labels.merging(["product_id": product]) { $1 } }

    private func begin() async {
        Paywalls.shared.seen(offer)
        async let plans: Void = load()
        if paywall.closeAfter > 0 { try? await Task.sleep(nanoseconds: UInt64(paywall.closeAfter * 1_000_000_000)) }
        canClose = true
        await plans
    }

    private func load() async {
        loading = true
        plans = (try? await Paywalls.shared.store.plans(paywall.products)) ?? []
        if plan == nil { selected = plans.first { $0.id == paywall.selected }?.id ?? plans.first?.id }
        loading = false
    }

    private func buy() async {
        guard let plan, !busy else { return }
        busy = true
        defer { busy = false }
        Paywalls.shared.track("purchase_started", labels(plan.id))
        do {
            switch try await Paywalls.shared.store.buy(plan.id) {
            case .bought(let sale):
                let paid: [String: Any] = ["price": sale.price, "currency": sale.currency, "trial": sale.trial]
                Paywalls.shared.track("purchase_completed", labels(sale.productID).merging(paid) { $1 })
                finish(.bought(sale))
            case .pending: finish(.pending)
            case .cancelled: Paywalls.shared.track("purchase_cancelled", labels(plan.id))
            }
        } catch {
            Paywalls.shared.track("purchase_failed", labels(plan.id).merging(["error": "\(type(of: error))"]) { $1 })
            problem = error.localizedDescription
        }
    }

    private func restore() async {
        busy = true
        defer { busy = false }
        do {
            let owned = try await Paywalls.shared.store.restore()
            guard !owned.isEmpty else { return problem = "There is nothing to restore on this Apple Account." }
            Paywalls.shared.track("purchase_restored", offer.labels)
            finish(.restored(owned))
        } catch {
            problem = error.localizedDescription
        }
    }

    private func finish(_ result: PaywallResult) {
        if result == .closed { Paywalls.shared.track("paywall_closed", offer.labels) }
        onFinish(result)
    }
}

private struct PlanRow: View {
    let plan: Plan, badge: String?, selected: Bool, tall: Bool, only: Bool, accent: Color
    let pick: () -> Void

    var body: some View {
        Button(action: pick) {
            Group {
                if tall {
                    VStack(spacing: 6) {
                        label.opacity(badge == nil ? 0 : 1)
                        Text(plan.name).font(.subheadline.weight(.semibold))
                        Text(plan.price).font(.title3.bold()).minimumScaleFactor(0.7).lineLimit(1)
                        small
                    }
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                } else {
                    HStack(spacing: 12) {
                        if !only {
                            Image(systemName: selected ? "largecircle.fill.circle" : "circle")
                                .font(.title3).foregroundStyle(selected ? accent : .secondary)
                        }
                        VStack(alignment: .leading, spacing: 3) {
                            HStack(spacing: 8) {
                                Text(plan.name).font(.headline)
                                if badge != nil { label }
                            }
                            small
                        }
                        Spacer(minLength: 8)
                        Text(plan.price).font(.headline)
                    }
                }
            }
            .padding(14)
            .contentShape(Rectangle())
            .background(accent.opacity(selected ? 0.08 : 0), in: shape)
            .overlay(shape.strokeBorder(selected ? accent : Color.secondary.opacity(0.35), lineWidth: selected ? 2 : 1))
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: 14, style: .continuous) }

    private var label: some View {
        Text(badge ?? " ").font(.caption.weight(.bold)).lineLimit(1).minimumScaleFactor(0.7)
            .padding(.horizontal, 7).padding(.vertical, 2)
            .foregroundStyle(accent.isLight ? Color.black : .white).background(accent, in: Capsule())
    }

    private var small: some View {
        Text(detail).font(.footnote).foregroundStyle(.secondary)
    }

    private var detail: String {
        var parts: [String] = []
        if case .free(let time) = plan.intro { parts.append("\(time.long) free") }
        if let each = plan.perMonth { parts.append("\(each) a month") }
        if parts.isEmpty { parts.append(plan.period.map { $0.count == 1 ? "Every \($0.each)" : "Every \($0.long)" } ?? "One payment") }
        return parts.joined(separator: tall ? "\n" : ", ")
    }
}

private struct Picture: View {
    let name: String

    var body: some View {
        Group {
            if let url = URL(string: name), url.scheme == "https" {
                AsyncImage(url: url) { $0.resizable().scaledToFill() } placeholder: { Color.secondary.opacity(0.12) }
            } else {
                Image(name).resizable().scaledToFill()
            }
        }
        .frame(maxWidth: .infinity).frame(height: 220).clipped()
        .accessibilityHidden(true)
    }
}

extension Color {
    /// "#RRGGBB"
    init?(hex: String) {
        guard let (r, g, b) = Color.parts(hex) else { return nil }
        self.init(red: r, green: g, blue: b)
    }

    static func parts(_ hex: String) -> (Double, Double, Double)? {
        let s = hex.hasPrefix("#") ? String(hex.dropFirst()) : hex
        guard s.count == 6, let n = UInt32(s, radix: 16) else { return nil }
        return (Double(n >> 16) / 255, Double(n >> 8 & 255) / 255, Double(n & 255) / 255)
    }

    /// Whether black words read better on it than white.
    var isLight: Bool {
        #if canImport(UIKit)
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0
        guard UIColor(self).getRed(&r, green: &g, blue: &b, alpha: nil) else { return false }
        #else
        guard let c = NSColor(self).usingColorSpace(.sRGB) else { return false }
        let (r, g, b) = (c.redComponent, c.greenComponent, c.blueComponent)
        #endif
        return 0.299 * r + 0.587 * g + 0.114 * b > 0.7
    }
}
