import SwiftUI

enum Times {
    static func reset(_ date: Date, zone: TimeZone = .autoupdatingCurrent) -> String {
        let formatter = DateFormatter()
        formatter.locale = .autoupdatingCurrent
        formatter.timeZone = zone
        formatter.dateFormat = "EEE d MMM"
        let day = formatter.string(from: date)
        formatter.setLocalizedDateFormatFromTemplate("jm")
        return day + ", " + formatter.string(from: date)
    }

    static func interval(_ seconds: TimeInterval) -> String {
        let minutes = Int(max(0, seconds) / 60)
        let hours = minutes / 60
        let days = hours / 24
        if days > 0 {
            return "\(days) day" + (days == 1 ? "" : "s") + (hours % 24 == 0 ? "" : " \(hours % 24) h")
        }
        if hours > 0 { return "\(hours) h" + (minutes % 60 == 0 ? "" : " \(minutes % 60) min") }
        return minutes == 0 ? "<1 min" : "\(minutes) min"
    }
}

extension Window {
    var figure: String {
        switch remaining {
        case .fraction: return percent + " left"
        case .dollars(let left, let limit):
            let style = FloatingPointFormatStyle<Double>.number.precision(.fractionLength(0...2))
            return "$\(left.formatted(style)) of $\(limit.formatted(style)) " + (name == Self.daily ? "today" : "left")
        }
    }

    var percent: String { "\(Int((remaining.share * 100).rounded()))%" }

    func countdown(_ now: Date) -> String {
        guard let resetsAt, resetsAt > now else { return "" }
        return Times.interval(resetsAt.timeIntervalSince(now))
    }
}

enum Allowance {
    case shared, exhausted(Date?), available(Window, Date?)

    static let sharedMessage = "Duet now uses your Claude limits."

    init(_ reading: Reading, now: Date) {
        guard case .duet(let end, _) = reading.extras, (end ?? .distantFuture) > now,
              let window = reading.windows.first else { self = .shared; return }
        if window.remaining.share == 0 && !window.expired(now) {
            self = .exhausted(window.resetsAt)
        } else { self = .available(window, end) }
    }
}

extension Store {
    func menuState(_ service: Service) -> ServiceState {
        let current = state(service)
        if service == .duet, case .needsSignIn = current { return .needsSignIn(last: nil) }
        guard service == .duet, case .ready(let reading, _) = current,
              case .shared = Allowance(reading, now: now) else { return current }
        return .ready(reading, failure: nil)
    }

    /// A service with a failure shows its own age, so the footer covers the rest.
    var oldestCurrent: Date? {
        status.services.values.compactMap { state in
            if case .ready(let reading, nil) = state { return reading.observedAt }
            return nil
        }.min()
    }

    func bank(for service: Service) -> Bank? {
        guard service == .claude || service == .codex else { return nil }
        let owner = service == .claude ? Service.duet : .codex
        // What was read before it was disconnected may have been used since.
        guard included(owner) else { return nil }
        let source = state(owner)
        guard case .ready(let reading, _) = source else { return nil }
        return reading.extras?.bank(at: now)
    }
}

struct MenuView: View {
    let store: Store
    let height: CGFloat
    let login: @MainActor (Bool) -> Void
    @State var open: String?

    var body: some View {
        VStack(spacing: 0) {
            ViewThatFits(in: .vertical) {
                table.fixedSize(horizontal: false, vertical: true)
                ScrollView { table }
            }
            Divider()
            footer
        }
        .frame(width: 420)
        .frame(maxHeight: height)
        .font(.system(size: 12))
        .monospacedDigit()
        .controlSize(.small)
        .task {
            while !Task.isCancelled {
                do { try await Task.sleep(for: .seconds(15)) } catch { return }
                store.now = Date()
            }
        }
    }

    private var table: some View {
        let lines = store.lines
        return VStack(alignment: .leading, spacing: 0) {
            columns(name: Text("Weekly limit"), share: nil, left: "Left", time: "Resets in")
                .foregroundStyle(.secondary).font(.system(size: 11)).frame(height: 24)
                .accessibilityHidden(true)
            ForEach(lines, id: \.id) { line in
                block(line, first: line.id == lines.first { $0.service == line.service }?.id)
            }
        }.padding(.horizontal, 16).padding(.vertical, 8)
    }

    @ViewBuilder private func block(_ line: Line, first: Bool) -> some View {
        let service = line.service, state = store.menuState(service)
        if let main = line.main {
            let expanded = open == line.id
            VStack(alignment: .leading, spacing: 4) {
                Button { open = expanded ? nil : line.id } label: { summary(line, main, expanded) }
                    .buttonStyle(.plain)
                    .accessibilityValue(expanded ? "Expanded" : "Collapsed")
                if expanded { detail(line, main) } else { urgent(line) }
                if service == .duet, main.low || line.others.contains(where: \.low) { duetNote(main, line.others) }
                if first { problem(service, state) }
            }.padding(.bottom, expanded ? 12 : 0)
        } else {
            HStack {
                title(line)
                Spacer()
                switch state {
                case .loading: Text(store.online ? "Checking…" : "Offline").foregroundStyle(.secondary)
                case .notAvailable(let reason): Text(reason).foregroundStyle(.secondary)
                case .needsSignIn: action(service, .login)
                case .ready where service == .duet: Text("Uses your Claude limits").foregroundStyle(.secondary)
                default: EmptyView()
                }
            }.frame(minHeight: 32)
            if service == .duet, case .needsSignIn = state { note(Failure.login.text(for: service)) }
            else if case .needsSignIn = state { EmptyView() } else { problem(service, state) }
        }
    }

    private func title(_ line: Line) -> some View {
        HStack(spacing: 4) {
            Text(line.service.short).font(.system(size: 13, weight: .medium))
            if let pool = line.pool { Text(pool).foregroundStyle(.secondary) }
        }.lineLimit(1)
    }

    private func summary(_ line: Line, _ main: Window, _ expanded: Bool) -> some View {
        let expired = main.expired(store.now)
        return columns(name: title(line), share: expired ? nil : main.remaining.share, left: expired ? "" : main.percent,
                       time: expired ? "Checking…" : main.countdown(store.now), low: main.low, chevron: expanded)
            .frame(height: 32).contentShape(Rectangle())
            .help(main.resetsAt.map { "Resets " + Times.reset($0) } ?? "")
            .accessibilityElement(children: .combine)
    }

    @ViewBuilder private func detail(_ line: Line, _ main: Window) -> some View {
        ForEach(line.others.indices, id: \.self) { index in smaller(line, line.others[index]) }
        if case .dollars = main.remaining { note(main.figure) }
        if let date = main.resetsAt, date > store.now { note("Resets " + Times.reset(date)) }
        switch store.state(line.service).reading?.extras {
        case .duet(let end?, _) where line.service == .duet: note("Offer ends " + Times.reset(end))
        case .codex(let credits?, _): note(credits.label())
        default: EmptyView()
        }
        if let bank = store.bank(for: line.service) { banked(bank) }
    }

    /// Only what would change the choice of service stays visible on a closed line.
    @ViewBuilder private func urgent(_ line: Line) -> some View {
        let windows = line.warnings(store.now)
        ForEach(windows.indices, id: \.self) { index in smaller(line, windows[index]) }
        if let bank = store.bank(for: line.service), bank.urgent { banked(bank) }
    }

    private func smaller(_ line: Line, _ window: Window) -> some View {
        let expired = window.expired(store.now)
        var name = line.label(window)
        if case .dollars = window.remaining { name = window.figure }
        return columns(name: Text(name), share: nil, left: expired ? "" : window.percent,
                       time: expired ? "Checking…" : window.countdown(store.now), low: window.low && !expired)
            .foregroundStyle(.secondary).frame(height: 16)
            .help(window.resetsAt.map { "Resets " + Times.reset($0) } ?? "")
            .accessibilityElement(children: .combine)
    }

    private func banked(_ bank: Bank) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(bank.label)
            if let date = bank.expiry { Text("Use by " + Times.reset(date)) }
        }.foregroundStyle(bank.urgent ? Color.orange : Color.secondary)
    }

    private func note(_ text: String) -> some View {
        Text(text).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
    }

    @ViewBuilder private func duetNote(_ main: Window, _ others: [Window]) -> some View {
        if main.remaining.share == 0, !main.expired(store.now) {
            note("Credit used up. " + Allowance.sharedMessage)
        } else if let daily = others.first(where: { $0.name == Window.daily }), daily.remaining.share == 0, !daily.expired(store.now) {
            note("Daily cap reached. " + Allowance.sharedMessage)
        }
    }

    @ViewBuilder private func problem(_ service: Service, _ state: ServiceState) -> some View {
        switch state {
        case .ready(let reading, let issue?): failure(service, issue, checked: reading.observedAt)
        case .needsSignIn(let last): failure(service, .login, checked: last?.observedAt)
        case .failed(let issue): failure(service, issue)
        case .toolNotInstalled: failure(service, .missing)
        default: EmptyView()
        }
    }

    private func columns(name: some View, share: Double?, left: String, time: String,
                         low: Bool = false, chevron: Bool? = nil) -> some View {
        HStack(spacing: 8) {
            name.frame(width: 172, alignment: .leading)
            GeometryReader { proxy in
                if let share {
                    ZStack(alignment: .leading) {
                        Capsule().fill(Color.primary.opacity(0.12))
                        Capsule().fill(low ? Color.orange : .primary).frame(width: proxy.size.width * share)
                    }
                }
            }.frame(height: 4).accessibilityHidden(true)
            Text(left).foregroundStyle(low ? AnyShapeStyle(Color.orange) : AnyShapeStyle(.foreground))
                .frame(width: 40, alignment: .trailing)
            Text(time).foregroundStyle(.secondary).frame(width: 80, alignment: .trailing)
            Image(systemName: "chevron.right").font(.system(size: 9, weight: .medium)).foregroundStyle(.tertiary)
                .rotationEffect(.degrees(chevron == true ? 90 : 0)).opacity(chevron == nil ? 0 : 1)
                .frame(width: 8).accessibilityHidden(true)
        }.lineLimit(1)
    }

    private func failure(_ service: Service, _ issue: Failure, checked: Date? = nil) -> some View {
        HStack {
            note(issue.text(for: service) + (checked.map {
                " Checked \(Times.interval(store.now.timeIntervalSince($0))) ago."
            } ?? ""))
            Spacer()
            action(service, issue)
        }.padding(.bottom, 8)
    }

    private func action(_ service: Service, _ issue: Failure) -> some View {
        let signIn = service.page != nil && [.login, .challenge].contains(issue)
        return Button(signIn ? "Sign in" : "Retry") {
            if signIn { store.signIn(service) } else { store.retry(service) }
        }.disabled(!store.online || (!signIn && store.jobs[service] != nil))
    }

    private var footer: some View {
        VStack(alignment: .leading, spacing: 4) {
            if store.saveFailed { Text("Couldn’t save the latest readings.") }
            if store.loginError { Text("Couldn’t change the login setting.") }
            HStack {
                if !store.online { Text("Offline") }
                else if !store.jobs.isEmpty { Text("Checking…") }
                else if let last = store.oldestCurrent {
                    Text(store.now.timeIntervalSince(last) < 60 ? "Updated just now" : "Updated \(Times.interval(store.now.timeIntervalSince(last))) ago")
                }
                Spacer()
                Button("Refresh") { store.refresh(all: true) }.disabled(!store.online || !store.jobs.isEmpty)
            }
            HStack {
                Toggle("Open at login", isOn: Binding(get: { store.loginEnabled }, set: { login($0) })).toggleStyle(.checkbox)
                Spacer()
                Button("Quit") { NSApp.terminate(nil) }
            }
        }.padding(.horizontal, 16).padding(.vertical, 8)
    }
}
