import SwiftUI

struct AppAlertButtons: View {
    let alert: AppAlert

    var body: some View {
        if let retry = alert.retry { Button(alert.retryLabel, action: retry) }
        if let alternative = alert.alternative { Button(alert.alternativeLabel, action: alternative) }
        if alert.retry != nil || alert.alternative != nil { Button("Cancel", role: .cancel) {} }
    }
}
