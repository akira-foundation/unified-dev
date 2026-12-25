import SwiftUI
import Core

struct DiscardConfirmation<Subject: Sendable>: ViewModifier {
    @Binding var subject: Subject?
    var alert: (Subject) -> DiscardAlert?
    var onConfirm: (Subject) -> Void

    private struct Question {
        var subject: Subject
        var alert: DiscardAlert
    }

    func body(content: Content) -> some View {
        let question = subject.flatMap { subject in
            alert(subject).map { Question(subject: subject, alert: $0) }
        }
        content.alert(
            question?.alert.title ?? "",
            isPresented: Binding(
                get: { subject != nil && question != nil },
                set: { if !$0 { subject = nil } }
            ),
            presenting: question
        ) { question in
            ForEach(question.alert.actions, id: \.label) { action in
                Button(action.label, role: Self.role(action.role)) {
                    if action.confirms { onConfirm(question.subject) }
                }
                .keyboardShortcut(action == question.alert.returnKey ? .defaultAction : nil)
            }
        } message: { question in
            Text(question.alert.body)
        }
    }

    private static func role(_ role: DiscardAlert.Role) -> ButtonRole {
        switch role {
        case .destructive: .destructive
        case .cancel: .cancel
        }
    }
}

extension DiscardConfirmation where Subject == Bool {
    init(isPresented: Binding<Bool>, alert: @escaping () -> DiscardAlert?, onConfirm: @escaping () -> Void) {
        self.init(
            subject: Binding(
                get: { isPresented.wrappedValue ? true : nil },
                set: { isPresented.wrappedValue = $0 ?? false }
            ),
            alert: { _ in alert() },
            onConfirm: { _ in onConfirm() }
        )
    }
}

extension View {
    func discardConfirmation(
        isPresented: Binding<Bool>,
        alert: @escaping () -> DiscardAlert?,
        onConfirm: @escaping () -> Void
    ) -> some View {
        modifier(DiscardConfirmation(isPresented: isPresented, alert: alert, onConfirm: onConfirm))
    }

    func discardConfirmation<Subject: Sendable>(
        _ subject: Binding<Subject?>,
        alert: @escaping (Subject) -> DiscardAlert,
        onConfirm: @escaping (Subject) -> Void
    ) -> some View {
        modifier(DiscardConfirmation(subject: subject, alert: alert, onConfirm: onConfirm))
    }
}
