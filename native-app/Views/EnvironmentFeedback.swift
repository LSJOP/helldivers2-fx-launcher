import SwiftUI

/// Lives below the original Check Environment control and is absent when healthy.
struct EnvironmentFeedback: View {
    @ObservedObject var state: AppState
    let failure: ErrorState?
    @Environment(\.interfaceTheme) private var theme
    @Environment(\.colorScheme) private var scheme
    private var colors: TacticalColors { .init(scheme: scheme, theme: theme) }
    private func t(_ key: String) -> String { state.t(key) }

    var body: some View {
        let review = state.review
        let findings = review.report?.observations ?? []
        VStack(alignment: .leading, spacing: 10) {
            if !findings.isEmpty {
                let primary = findings.first(where: { $0.grade == .repairable }) ??
                    findings.first(where: { $0.grade == .manual }) ?? findings[0]
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Label(t(primary.grade.key), systemImage: primary.grade == .unavailable
                          ? "questionmark.circle" : "exclamationmark.triangle")
                        .font(TacticalTypography.body.bold()).foregroundStyle(colors.warning)
                    Spacer(minLength: 10)
                    Button { state.navigateToPage(.logs) } label: {
                        Label(t("ui.187"), systemImage: "doc.text")
                    }
                    .buttonStyle(.plain).foregroundStyle(colors.accent)
                    .accessibilityIdentifier("environment.logs")
                }
                if let issue = primary.issue {
                    Text(t(issue.key)).fixedSize(horizontal: false, vertical: true)
                }
                if let proposal = review.proposal, state.selectedFXRunning != false {
                    preview(proposal)
                }
                let rest = findings.filter { $0.issue != primary.issue }
                if !rest.isEmpty {
                    DisclosureGroup(String(format: t("ui.health.more"), rest.count)) {
                        VStack(alignment: .leading, spacing: 6) {
                            ForEach(rest) { item in
                                if let issue = item.issue {
                                    Text(t(item.grade.key) + " · " + t(issue.key))
                                        .fixedSize(horizontal: false, vertical: true)
                                }
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.top, 6)
                    }.foregroundStyle(colors.muted)
                }
            }
            if let failure {
                if findings.contains(where: { $0.issue == .uncertain || $0.issue == .credentials }) {
                    Text(failure.message(state.languageCode))
                        .foregroundStyle(colors.muted).fixedSize(horizontal: false, vertical: true)
                }
                CredentialRecoveryAction(state: state, error: failure)
            }
            if let cached = state.offlineDiagnosis {
                let when = cached.date.formatted(date: .numeric, time: .shortened)
                let last = cached.observations.first?.issue.map { t($0.key) } ?? t("ui.health.normal")
                Label(String(format: t("ui.health.offline"), when) + " · " + last, systemImage: "clock")
                    .foregroundStyle(colors.muted).fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("environment.offline")
            }
        }
        .font(TacticalTypography.caption)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityIdentifier("dashboard.fx-check-environment.error")
    }

    private func preview(_ proposal: EnvironmentHealth.Proposal) -> some View {
        let items = proposal.components.map { name -> String in
            if proposal.action == .setup || proposal.action == .restore {
                if name == "proton" { return ProtonJERelease.version }
                return name == "launch" ? t("ui.health.options") : t("ui.health.mapping")
            }
            return name
        }
        return VStack(alignment: .leading, spacing: 8) {
            Text(t(proposal.action.key))
                .fixedSize(horizontal: false, vertical: true)
            if items.count > 3 {
                DisclosureGroup(String(format: t("ui.health.modCount"), items.count)) {
                    Text(verbatim: items.joined(separator: " · "))
                        .fixedSize(horizontal: false, vertical: true)
                }
            } else {
                Text(verbatim: items.joined(separator: " · ")).fontWeight(.medium).foregroundStyle(colors.accent)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if !proposal.changedLaunchKeys.isEmpty {
                Text(verbatim: proposal.changedLaunchKeys.joined(separator: " · "))
                    .foregroundStyle(colors.muted).fixedSize(horizontal: false, vertical: true)
            }
            if proposal.removesDX11 {
                Text(t("ui.health.removeDX11")).fixedSize(horizontal: false, vertical: true)
            }
            if proposal.action == .graphics {
                Text(t("ui.health.steamRestart")).foregroundStyle(colors.warning)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if proposal.needsRestart {
                Text(t("ui.health.restart")).foregroundStyle(colors.warning)
                    .fixedSize(horizontal: false, vertical: true)
            }
            TacticalButton(title: t("ui.health.confirm"), symbol: "wrench.and.screwdriver", primary: true,
                           disabledReason: state.canCheckFXEnvironment ? nil : t("ui.224")) {
                state.confirmEnvironmentRepair(proposal.id)
            }
            .accessibilityIdentifier("environment.repair")
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(colors.accent.opacity(0.075), in: .rect(cornerRadius: 9))
        .accessibilityIdentifier("environment.preview")
    }
}
