import SwiftUI

// What the window shows of a coding agent (AgentControl). When one
// connects, the question, rising from the foot of the window with the
// page's own questions, in the window it asked in only. While it is
// allowed, a ring of light round the stage, with what is using Quo and Stop
// hanging from its top edge, and a pointer of its own where it clicks
// (AgentRing.swift); the tab it is working in wears a dot on its icon's
// corner (AgentMark), and Stop is on that row under the pointer and in
// File › Stop Agent, all for as long as it is connected, and gone with it.
//
// Neither the question nor its buttons take the keys: Return never allows,
// and nothing an agent sends reaches these buttons, which only a click of
// yours presses: a press through Accessibility, with no mouse event in the
// window behind it, is ignored (AgentRules.isClick). Mouse events made up by
// another process trusted with Accessibility and input are out of scope.

struct AgentBar: View {
    @ObservedObject var browser: Browser
    @ObservedObject private var agents = AgentControl.shared

    var body: some View {
        let waiting = agents.askingSessions
        Group {
            // Which window it asked in is the session's to say, once it has
            // said hello: watched there, not here. Queued questions show one
            // at a time so each click unambiguously answers one agent.
            if let session = waiting.first, session.browser === browser {
                AgentQuestion(session: session, waiting: waiting.count)
                    .id(session.id)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(Motion.settle, value: waiting.first?.id)
    }
}

/// On the icon's corner of a tab an agent opened, the row's layout never
/// changing for it: a faint hollow ring for as long as the tab is open, so
/// it's always told from yours, ringed with the row's ground so it reads on
/// any icon. While the agent works in a tab the row itself says so, with
/// the light passing over it and the three dots (SideRow).
struct AgentMark: View {
    @ObservedObject var tab: Tab

    var body: some View {
        if tab.agent, !tab.agentWorking {
            Circle()
                .strokeBorder(Palette.muted, lineWidth: 1)
                .frame(width: 5.5, height: 5.5)
                .padding(1.5)
                .background(Circle().fill(Palette.ground))
                .offset(x: 3, y: 3)
                .allowsHitTesting(false)
                .help("Opened by a coding agent")
        }
    }
}

/// Stop, on the row of the tab an agent is working in, under the pointer.
struct AgentRowStop: View {
    let tab: Tab
    @ObservedObject private var agents = AgentControl.shared

    private var label: String {
        let working = agents.allowedSessions.filter { $0.workingOn === tab }
        guard working.count == 1, let only = working.first else {
            return working.count > 1 ? "Stop the \(working.count) coding agents working on this tab. Their tabs stay where they are."
                                     : "Stop the coding agent. Its tabs stay where they are."
        }
        return "Stop \(agents.displayName(for: only)). Its tabs stay where they are."
    }

    var body: some View {
        Button { AgentControl.shared.stopSession(for: tab) } label: {
            Text("Stop")
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(Palette.ink)
                .padding(.horizontal, 7)
                .padding(.vertical, 2)
                .background(Palette.ground, in: Capsule())
                .overlay(Capsule().strokeBorder(Palette.hairline, lineWidth: 1))
                .contentShape(Capsule())
        }
        .buttonStyle(PressStyle())
        .help(label)
    }
}

/// File › Stop Agent: there while one or more agents are connected.
struct StopAgentMenuItem: View {
    @ObservedObject private var agents = AgentControl.shared

    var body: some View {
        let allowed = agents.allowedSessions
        if allowed.count > 1 {
            Button("Stop All Agents (\(allowed.count))") {
                AgentControl.shared.stopSession()
            }
            .shortcut("file.stopAgent")
            Menu("Stop Agent") {
                ForEach(allowed) { session in
                    Button("Stop \(agents.displayName(for: session, among: allowed))") {
                        AgentControl.shared.stopSession(session)
                    }
                }
            }
        } else {
            Button(allowed.first.map { "Stop \($0.client)" } ?? "Stop Agent") {
                AgentControl.shared.stopSession()
            }
            .shortcut("file.stopAgent")
            .disabled(allowed.isEmpty)
        }
    }
}

/// What the line says.
enum AgentWords {
    @MainActor
    static func line(_ session: AgentSession) -> String {
        session.busy ? "\(session.client) is using \(Store.name)" : "\(session.client), idle"
    }

    /// Said for a few seconds once let in without asking.
    @MainActor
    static func admitted(_ session: AgentSession) -> String {
        "\(session.client) let in automatically"
    }

    /// In the strip, where there is room for one short line.
    @MainActor
    static func short(_ session: AgentSession) -> String {
        session.auto ? "\(session.client) · Allowed automatically" : line(session)
    }

    /// Summary line when multiple agents are active in the same window.
    @MainActor
    static func multiLine(_ sessions: [AgentSession]) -> String {
        if let admitted = sessions.last(where: \.justAdmitted) {
            return "\(admitted.client) let in automatically · \(sessions.count) active"
        }
        let busy = sessions.filter(\.busy).count
        if busy == 0 { return "\(sessions.count) agents, idle" }
        return "\(sessions.count) agents using \(Store.name)"
    }
}

/// "Claude Code wants to use Search", Allow or Don't Allow.
private struct AgentQuestion: View {
    @ObservedObject var session: AgentSession
    var waiting: Int = 1

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: "cursorarrow.rays")
                    .font(.system(size: 13))
                    .foregroundStyle(Palette.muted)
                    .padding(.top, 2)
                VStack(alignment: .leading, spacing: 4) {
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text(AgentControl.fullOn ? "“\(session.client)” wants full control of \(Store.name)"
                                                 : "“\(session.client)” wants to use \(Store.name)")
                            .font(.system(size: 12.5, weight: .medium))
                            .foregroundStyle(Palette.ink)
                        if waiting > 1 {
                            Spacer(minLength: 4)
                            Text("1 of \(waiting)")
                                .font(.system(size: 10.5, weight: .medium))
                                .foregroundStyle(Palette.muted)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 1.5)
                                .background(Palette.ink.opacity(0.06), in: Capsule())
                        }
                    }
                    Text(detail)
                        .font(.system(size: 11.5))
                        .foregroundStyle(Palette.muted)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            // Ticked only by a fresh click on it, as Allow is pressed. With
            // full control there is nothing to tick: every tab is in it.
            if !AgentControl.fullOn {
            Toggle("Let it see my open tabs", isOn: Binding(
                get: { session.wantsTabs },
                set: { _ in AgentControl.shared.toggleTabs(event: NSApp.currentEvent) }))
                .toggleStyle(.checkbox)
                .background(ClickSpot { AgentControl.shared.tabsBox = $0 })
                .font(.system(size: 12))
                .foregroundStyle(Palette.ink)
                .padding(.leading, 23)
            }
            // Offered only for a program its signature names (AgentTrust);
            // otherwise, why not.
            if let why = session.noAlways {
                Text("Can't be remembered: \(why).")
                    .font(.system(size: 10.5))
                    .foregroundStyle(Palette.muted)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.leading, 23)
            } else {
                Toggle("Always allow \(session.client)", isOn: Binding(
                    get: { session.wantsAlways },
                    set: { _ in AgentControl.shared.toggleAlways(event: NSApp.currentEvent) }))
                    .toggleStyle(.checkbox)
                    .background(ClickSpot { AgentControl.shared.alwaysBox = $0 })
                    .font(.system(size: 12))
                    .foregroundStyle(Palette.ink)
                    .padding(.leading, 23)
                    .help(alwaysHelp)
            }
            HStack(spacing: 12) {
                Spacer(minLength: 8)
                Button { AgentControl.shared.answer(allow: false, event: NSApp.currentEvent) } label: {
                    Text("Don't Allow")
                        .padding(.horizontal, 8)
                        .padding(.vertical, 6)
                        .contentShape(Rectangle())
                        .background(ClickSpot { AgentControl.shared.refuseButton = $0 })
                }
                Button { AgentControl.shared.answer(allow: true, event: NSApp.currentEvent) } label: {
                    Text("Allow")
                        .foregroundStyle(Palette.ground)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(Palette.ink, in: Capsule())
                        .background(ClickSpot { AgentControl.shared.allowButton = $0 })
                }
            }
            .font(.system(size: 12))
            .foregroundStyle(Palette.ink)
            .buttonStyle(PressStyle())
        }
        .frame(maxWidth: 420, alignment: .leading)
        .padding(16)
        .background(Palette.ground, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(Palette.hairline, lineWidth: 1))
        .shadow(color: .black.opacity(0.12), radius: 20, y: 6)
        .padding(.horizontal, 16)
    }

    private var alwaysHelp: String {
        guard let launcher = session.launcher else { return "" }
        return "Next time, if it is started by \(launcher.name), signed by \(launcher.who), and calls itself “\(session.client)”, "
            + "it is let in without asking, for 30 days at most and 7 after it was last used, seeing only its own tabs. "
            + "Stop shows as ever, and stopping it asks again next time. Forget it in Settings › AI & Agents."
    }

    /// The name is the program's own word for itself; this is macOS's.
    private var detail: String {
        let from = session.program.isEmpty ? "" : "From \(session.program) on this Mac. "
        if AgentControl.fullOn {
            return from + "It can use all of \(Store.name) as you can: your tabs and sign-ins, windows, spaces, "
                + "bookmarks, history, settings and every menu command, until you press Stop. "
                + "It never sees passwords, card numbers, one-time codes or private tabs."
        }
        return from + "It works in tabs of its own while you watch, until you press Stop. "
            + "It never sees passwords, card numbers, private tabs or Settings."
    }
}

/// An AppKit view the size of the control it sits behind, so a click can be
/// checked to have landed on that control (AgentRules.isClick). It takes no
/// clicks itself.
struct ClickSpot: NSViewRepresentable {
    let made: (NSView) -> Void

    final class Spot: NSView {
        override func hitTest(_ point: NSPoint) -> NSView? { nil }
    }

    func makeNSView(context: Context) -> NSView {
        let view = Spot()
        made(view)
        return view
    }

    func updateNSView(_ view: NSView, context: Context) {}
}
