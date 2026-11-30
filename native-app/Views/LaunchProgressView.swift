import SwiftUI

struct LaunchProgressView: View {
    @ObservedObject var state: AppState
    @ObservedObject var tasks: TaskManager
    var body: some View {
        TacticalPanel(number: "L", title: state.t("ui.088"), symbol: "play.rectangle") {
            Text(state.launchSession.current.title(state.languageCode)).font(TacticalTypography.module)
            if let failure = state.launchSession.failure {
                let stage = failure.details["stage"]?.text.flatMap(LaunchStage.init(rawValue:))
                TacticalWarningBanner(text: (stage?.title(state.languageCode) ?? state.t("ui.175")) + " · " + failure.message(state.languageCode), isError: true)
            }
            TacticalInfoRow(title: state.t("ui.188"), value: state.t(state.launchSession.mainMenuConfirmedAt != nil ? "ui.376" : "ui.033"))
            TacticalInfoRow(title: state.t("ui.310"), value: state.t(state.launchSession.singlePlayerConfirmedAt != nil ? "ui.376" : "ui.033"))
            Button(state.t("ui.155")) { state.confirmMainMenu() }
                .disabled(tasks.busy || !state.launchSession.processDetected || state.launchSession.mainMenuConfirmedAt != nil)
            Button(state.t("ui.154")) { state.confirmSinglePlayer() }
                .disabled(tasks.busy || !state.launchSession.processDetected || state.launchSession.mainMenuConfirmedAt == nil || state.launchSession.singlePlayerConfirmedAt != nil)
            Button(state.t("ui.259")) { state.runOperation("observe_launch", params: ["confirmed": .bool(true)]) }
                .disabled(tasks.busy || state.fxSelection.selected == nil)
        }
    }
}
