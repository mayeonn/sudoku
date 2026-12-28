// RecordsViewModel.swift
// sudoku

import Combine
import Foundation
import Observation

@MainActor
@Observable
final class RecordsViewModel {
    enum LoadState: Equatable {
        case loading
        case loaded(PersonalRecordsSummary)
        case failed(String)
    }

    private(set) var loadState: LoadState = .loading
    @ObservationIgnored private let notificationCenter: NotificationCenter
    @ObservationIgnored private var repository: (any LocalGameRecordStore)?
    @ObservationIgnored private var cancellables: Set<AnyCancellable> = []

    init(notificationCenter: NotificationCenter = .default) {
        self.notificationCenter = notificationCenter
    }

    func start(repository: any LocalGameRecordStore) {
        self.repository = repository
        if cancellables.isEmpty {
            for name in [Notification.Name.NSCalendarDayChanged, .NSSystemTimeZoneDidChange] {
                notificationCenter.publisher(for: name)
                    .sink { [weak self] _ in
                        Task { @MainActor in self?.refresh() }
                    }
                    .store(in: &cancellables)
            }
        }
        refresh()
    }

    func sceneBecameActive() {
        refresh()
    }

    func refresh() {
        guard let repository else { return }
        loadState = .loading
        do {
            loadState = .loaded(try LoadPersonalRecordsUseCase(repository: repository).execute())
        } catch {
            loadState = .failed(String(localized: "records.loadError"))
        }
    }
}
