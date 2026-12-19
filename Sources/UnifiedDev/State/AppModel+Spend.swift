import Foundation
import Core

extension AppModel {
    func startSpendIndexing() {
        guard let store else { return }
        spendIndexTask?.cancel()
        let indexer = spendIndexer ?? SpendIndexer(store: store)
        spendIndexer = indexer
        spendIndexTask = Task { [weak self] in
            while !Task.isCancelled {
                self?.noteSpendRead()
                _ = try? await indexer.refresh()
                await self?.reloadSpend()
                try? await Task.sleep(for: .seconds(SpendPollSchedule.interval))
            }
        }
    }

    func refreshSpend(after gap: TimeInterval = SpendPollSchedule.onDemandFloor) {
        guard let indexer = spendIndexer,
              SpendPollSchedule.isDue(lastReadAt: lastSpendReadAt, at: Date(), after: gap)
        else { return }
        lastSpendReadAt = Date()
        Task { [weak self] in
            _ = try? await indexer.refresh()
            await self?.reloadSpend()
        }
    }

    func noteSpendRead() {
        lastSpendReadAt = Date()
    }

    func reloadSpend() async {
        guard let store else { return }
        let since = SpendSpan.month.start(from: Date(), calendar: .current)
        let read = await SpendDaysState.read(store, since: since)
        var loaded = spendDaysState
        loaded.apply(read)
        if spendDaysState != loaded { spendDaysState = loaded }
        reloadSpendAccounts()
        let census = (try? await store.setting(SpendCensus.settingKey))
            .flatMap { try? JSONDecoder().decode(SpendCensus.self, from: Data($0.utf8)) }
        if let census, spendCensus != census { spendCensus = census }
    }

    func spendBoard(span: SpendSpan, at now: Date = Date()) -> SpendBoard {
        SpendBoard.make(spendInput(span: span, at: now))
    }

    func showSpendAccounts(span: SpendSpan, as viewer: SpendViewerID) {
        guard let read = spendAccountsReader() else { return }
        spendAccounts.show(viewer, span: span, read: read)
    }

    func reloadSpendAccounts() {
        guard let read = spendAccountsReader() else { return }
        spendAccounts.reload(read: read)
    }

    private func spendAccountsReader() -> SpendAccountsModel.Reader? {
        guard let store else { return nil }
        let days = profileSpendDays
        let standing = spendDaysState.standing
        let profile = activeProfileID
        return { span, now in
            await SpendBoard.accountsState(
                SpendBoard.Input(days: days, standing: standing, window: span, now: now, calendar: .current),
                reading: store,
                in: profile
            )
        }
    }

    private var profileSpendDays: [SpendDay] {
        SpendProjects.days(spendDaysState.days, in: activeProfileID, workspaces: workspaces, repos: repos)
    }

    private func spendInput(span: SpendSpan, at now: Date) -> SpendBoard.Input {
        SpendBoard.Input(
            days: profileSpendDays,
            standing: spendDaysState.standing,
            workspaces: workspaces,
            repos: repos,
            census: spendCensus,
            installed: SpendProviders.onThisMac(
                accounts: accounts,
                quotas: quotas,
                unanswered: unansweredQuotaProviders,
                withoutLimits: quotalessProviders,
                census: spendCensus
            ),
            window: span,
            now: now,
            calendar: .current
        )
    }
}
