/**
 * [INPUT]: 依赖 Combine、StorageManager、AppSettings、PasteSimulator 与 SoundManager
 * [OUTPUT]: 提供主窗口状态与交互控制器 MainWindowViewModel，封装防抖异步 FTS5 检索、缓存派生列表与汇总指标、快捷键分发与粘贴调度
 * [POS]: MVVM 协调层，解耦 MainWindowView 的 UI 渲染与业务逻辑
 * [PROTOCOL]: Update this header on change, then check GEMINI.md
 */

import Foundation
import Combine
import SwiftUI
import AppKit

@MainActor
public final class MainWindowViewModel: ObservableObject {
    @Published public var searchText: String = ""
    @Published public var selectedFilter: ClipFilter = .all
    @Published public var selectedGroupId: UUID? = nil
    @Published public var selectedItemId: UUID? = nil
    @Published public var keyboardScrollTarget: UUID? = nil
    @Published public var showSettings: Bool = false
    @Published public var showNewGroupModal: Bool = false
    @Published public var editingGroup: ClipGroup? = nil
    @Published public var toastMessage: String? = nil
    @Published public var dismissedUpdateVersion: String? = nil
    @Published public var panelShowToken: Int = 0
    @Published public var isAccessibilityGranted: Bool = PasteSimulator.shared.isAccessibilityTrusted
    @Published public var dismissedAccessibilityBanner: Bool = false

    @Published public private(set) var displayedItems: [ClipItem] = []
    @Published public private(set) var groupCounts: [UUID: Int] = [:]
    @Published public private(set) var pinnedCount: Int = 0
    @Published public private(set) var groupMap: [UUID: ClipGroup] = [:]

    private var cancellables = Set<AnyCancellable>()
    private var searchTask: Task<Void, Never>?
    private var searchGeneration: UInt64 = 0
    private var lastMatchedSearchIds: Set<UUID>? = nil
    
    public init() {
        let storage = StorageManager.shared
        recomputeSummaryMetrics(from: storage.items, groups: storage.groups)
        applyLocalFilter(from: storage.items, matchedIds: nil, resetSelection: true)

        storage.$items
            .dropFirst()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] newItems in
                guard let self = self else { return }
                self.recomputeSummaryMetrics(from: newItems, groups: StorageManager.shared.groups)
                self.refreshForDataChange(items: newItems)
            }
            .store(in: &cancellables)

        storage.$groups
            .dropFirst()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] newGroups in
                guard let self = self else { return }
                self.recomputeSummaryMetrics(from: StorageManager.shared.items, groups: newGroups)
            }
            .store(in: &cancellables)

        $searchText
            .dropFirst()
            .removeDuplicates()
            .sink { [weak self] newQuery in
                self?.handleSearchTextChanged(newQuery)
            }
            .store(in: &cancellables)

        // React immediately when Accessibility / System & App Protection Override changes in System Settings
        DistributedNotificationCenter.default()
            .publisher(for: Notification.Name("com.apple.accessibility.api"))
            .debounce(for: .milliseconds(250), scheduler: DispatchQueue.main)
            .sink { [weak self] _ in
                self?.refreshAccessibility()
            }
            .store(in: &cancellables)
    }

    private func recomputeSummaryMetrics(from items: [ClipItem], groups: [ClipGroup]) {
        let metrics = summaryMetrics(for: items, groups: groups)
        self.groupCounts = metrics.groupCounts
        self.pinnedCount = metrics.pinnedCount
        self.groupMap = metrics.groupMap
    }

    private func applyLocalFilter(
        from items: [ClipItem],
        matchedIds: Set<UUID>?,
        resetSelection: Bool
    ) {
        var list = items
        if let gId = selectedGroupId {
            list = list.filter { $0.groupId == gId }
        } else {
            switch selectedFilter {
            case .all:
                break
            case .text:
                list = list.filter { $0.type == .text }
            case .image:
                list = list.filter { $0.type == .image }
            case .color:
                list = list.filter { $0.type == .color }
            case .url:
                list = list.filter { $0.type == .url }
            case .file:
                list = list.filter { $0.type == .file }
            case .pinned:
                list = list.filter { $0.isPinned }
            }
        }
        if let matchedIds = matchedIds {
            list = list.filter { matchedIds.contains($0.id) }
        }
        displayedItems = list
        if resetSelection {
            selectedItemId = list.first?.id
        } else if let currentId = selectedItemId, !list.contains(where: { $0.id == currentId }) {
            selectedItemId = list.first?.id
        } else if selectedItemId == nil {
            selectedItemId = list.first?.id
        }
    }

    private func handleSearchTextChanged(_ newQuery: String) {
        let trimmed = newQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        searchTask?.cancel()
        searchGeneration &+= 1
        let generation = searchGeneration

        if trimmed.isEmpty {
            lastMatchedSearchIds = nil
            searchTask = Task { @MainActor [weak self] in
                guard let self = self, self.searchGeneration == generation else { return }
                self.applyLocalFilter(from: StorageManager.shared.items, matchedIds: nil, resetSelection: true)
            }
            return
        }

        searchTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 120_000_000)
            guard !Task.isCancelled else { return }
            let ids = await StorageManager.shared.searchMatchingIdsAsync(query: trimmed)
            guard !Task.isCancelled, let self = self, self.searchGeneration == generation else { return }
            self.lastMatchedSearchIds = ids
            self.applyLocalFilter(from: StorageManager.shared.items, matchedIds: ids, resetSelection: true)
        }
    }

    private func refreshForDataChange(items: [ClipItem]) {
        let trimmed = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            lastMatchedSearchIds = nil
            applyLocalFilter(from: items, matchedIds: nil, resetSelection: false)
            return
        }

        searchTask?.cancel()
        searchGeneration &+= 1
        let generation = searchGeneration
        searchTask = Task { @MainActor [weak self] in
            let ids = await StorageManager.shared.searchMatchingIdsAsync(query: trimmed)
            guard !Task.isCancelled, let self = self, self.searchGeneration == generation else { return }
            self.lastMatchedSearchIds = ids
            self.applyLocalFilter(from: StorageManager.shared.items, matchedIds: ids, resetSelection: false)
        }
    }
    
    public func filteredItems(
        from items: [ClipItem],
        filter: ClipFilter? = nil,
        groupId: UUID?? = nil,
        search: String? = nil
    ) -> [ClipItem] {
        let activeFilter = filter ?? selectedFilter
        let activeGroupId = groupId ?? selectedGroupId
        let activeSearch = search ?? searchText
        
        var list = items
        if let gId = activeGroupId {
            list = list.filter { $0.groupId == gId }
        } else {
            switch activeFilter {
            case .all:
                break
            case .text:
                list = list.filter { $0.type == .text }
            case .image:
                list = list.filter { $0.type == .image }
            case .color:
                list = list.filter { $0.type == .color }
            case .url:
                list = list.filter { $0.type == .url }
            case .file:
                list = list.filter { $0.type == .file }
            case .pinned:
                list = list.filter { $0.isPinned }
            }
        }
        
        let trimmed = activeSearch.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty {
            let matchedIds = StorageManager.shared.searchMatchingIds(query: trimmed)
            list = list.filter { matchedIds.contains($0.id) }
        }
        return list
    }
    
    public func summaryMetrics(
        for items: [ClipItem],
        groups: [ClipGroup]
    ) -> (groupCounts: [UUID: Int], pinnedCount: Int, groupMap: [UUID: ClipGroup]) {
        var groupCounts: [UUID: Int] = [:]
        var pinnedCount = 0
        for item in items {
            if item.isPinned { pinnedCount += 1 }
            if let gId = item.groupId { groupCounts[gId, default: 0] += 1 }
        }
        let groupMap = Dictionary(uniqueKeysWithValues: groups.map { ($0.id, $0) })
        return (groupCounts, pinnedCount, groupMap)
    }
    
    public func currentSelectedItem(in items: [ClipItem]) -> ClipItem? {
        if let id = selectedItemId, let found = items.first(where: { $0.id == id }) {
            return found
        }
        return items.first
    }
    
    public func selectFilter(_ filter: ClipFilter) {
        selectedFilter = filter
        selectedGroupId = nil
        let trimmed = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        applyLocalFilter(
            from: StorageManager.shared.items,
            matchedIds: trimmed.isEmpty ? nil : lastMatchedSearchIds,
            resetSelection: true
        )
        keyboardScrollTarget = selectedItemId
    }
    
    public func toggleGroupSelection(_ group: ClipGroup) {
        let nextGroupId = (selectedGroupId == group.id) ? nil : group.id
        selectedGroupId = nextGroupId
        let trimmed = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        applyLocalFilter(
            from: StorageManager.shared.items,
            matchedIds: trimmed.isEmpty ? nil : lastMatchedSearchIds,
            resetSelection: true
        )
        keyboardScrollTarget = selectedItemId
    }

    public func selectGroup(_ group: ClipGroup) {
        selectedGroupId = group.id
        let trimmed = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        applyLocalFilter(
            from: StorageManager.shared.items,
            matchedIds: trimmed.isEmpty ? nil : lastMatchedSearchIds,
            resetSelection: true
        )
        keyboardScrollTarget = selectedItemId
    }

    public func clearGroupSelection() {
        selectedGroupId = nil
        let trimmed = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        applyLocalFilter(
            from: StorageManager.shared.items,
            matchedIds: trimmed.isEmpty ? nil : lastMatchedSearchIds,
            resetSelection: true
        )
        keyboardScrollTarget = selectedItemId
    }
    
    public func openNewGroupModal() {
        editingGroup = nil
        showNewGroupModal = true
    }
    
    public func openEditGroupModal(_ group: ClipGroup) {
        editingGroup = group
        showNewGroupModal = true
    }
    
    public func closeGroupModal() {
        showNewGroupModal = false
        editingGroup = nil
    }
    
    public func onPanelWillShow() {
        showSettings = false
        closeGroupModal()
        panelShowToken &+= 1
        refreshAccessibility()
        ClipboardMonitor.shared.refreshPasteboardAccess()
    }
    
    public func onPanelDidHide() {
        showSettings = false
        closeGroupModal()
    }
    
    public func refreshAccessibility() {
        isAccessibilityGranted = PasteSimulator.shared.isAccessibilityTrusted
    }
    
    public func triggerPaste(item: ClipItem, plainTextOnly: Bool = false, onClose: @escaping () -> Void) {
        let success = PasteSimulator.shared.paste(item: item, plainTextOnly: plainTextOnly, closeAction: onClose)
        if !success {
            showToast("已复制到剪贴板，按 ⌘V 粘贴（授权「\(PasteSimulator.permissionPaneTitle)」可自动粘贴）")
        }
    }
    
    public func copyItem(_ item: ClipItem) {
        PasteSimulator.shared.copyToPasteboard(item: item)
        SoundManager.shared.playCopy()
        showToast("已复制到剪贴板")
    }
    
    public func copyTextToPasteboard(_ text: String, notice: String) {
        ClipboardMonitor.shared.isSelfCopying = true
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setString(text, forType: .string)
        ClipboardMonitor.shared.syncChangeCount()
        SoundManager.shared.playCopy()
        showToast(notice)
    }
    
    public func deleteItem(_ item: ClipItem, in currentItems: [ClipItem]) {
        if let idx = currentItems.firstIndex(where: { $0.id == item.id }) {
            if currentItems.count > 1 {
                if idx < currentItems.count - 1 {
                    selectedItemId = currentItems[idx + 1].id
                } else if idx > 0 {
                    selectedItemId = currentItems[idx - 1].id
                }
            } else {
                selectedItemId = nil
            }
        }
        StorageManager.shared.deleteItem(id: item.id)
        SoundManager.shared.playDelete()
    }
    
    public func showToast(_ message: String) {
        withAnimation {
            toastMessage = message
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) { [weak self] in
            withAnimation {
                if self?.toastMessage == message {
                    self?.toastMessage = nil
                }
            }
        }
    }
    
    public func handleKeyEvent(_ event: NSEvent, onClose: @escaping () -> Void) -> Bool {
        // Escape (53): Close modal -> Clear search -> Close window
        if event.keyCode == 53 {
            if showSettings {
                showSettings = false
                return true
            }
            if showNewGroupModal {
                closeGroupModal()
                return true
            }
            if !searchText.isEmpty {
                searchText = ""
                return true
            }
            onClose()
            return true
        }
        
        // Do not intercept Enter, Backspace, arrows, or 1~9 while a modal overlay is open
        if showSettings || showNewGroupModal {
            return false
        }
        
        let items = displayedItems
        guard !items.isEmpty else { return false }
        
        let selectedItem = currentSelectedItem(in: items)
        let currentIdx = items.firstIndex(where: { $0.id == selectedItem?.id }) ?? 0
        
        // Down Arrow (125)
        if event.keyCode == 125 {
            if currentIdx < items.count - 1 {
                let nextId = items[currentIdx + 1].id
                selectedItemId = nextId
                keyboardScrollTarget = nextId
            }
            return true
        }
        
        // Up Arrow (126)
        if event.keyCode == 126 {
            if currentIdx > 0 {
                let prevId = items[currentIdx - 1].id
                selectedItemId = prevId
                keyboardScrollTarget = prevId
            }
            return true
        }
        
        // Return / Enter (36) — Shift+Return pastes as plain text
        if event.keyCode == 36, let item = selectedItem {
            let plainOnly = event.modifierFlags.contains(.shift)
            triggerPaste(item: item, plainTextOnly: plainOnly, onClose: onClose)
            return true
        }
        
        // Delete / Backspace (51)
        if event.keyCode == 51, searchText.isEmpty, let item = selectedItem {
            deleteItem(item, in: items)
            return true
        }
        
        // Command + P: Toggle Pin
        if event.modifierFlags.contains(.command), event.charactersIgnoringModifiers == "p", let item = selectedItem {
            StorageManager.shared.togglePin(id: item.id)
            return true
        }
        
        // Command + C: Copy selected item
        if event.modifierFlags.contains(.command), event.charactersIgnoringModifiers == "c", let item = selectedItem {
            copyItem(item)
            return true
        }
        
        // Number Keys 1~9: Direct paste when search is empty (ignore Cmd/Option/Ctrl combos)
        if searchText.isEmpty,
           !event.modifierFlags.contains(.command),
           !event.modifierFlags.contains(.option),
           !event.modifierFlags.contains(.control),
           let char = event.charactersIgnoringModifiers,
           let num = Int(char),
           num >= 1 && num <= 9 {
            let targetIdx = num - 1
            if targetIdx < items.count {
                triggerPaste(item: items[targetIdx], onClose: onClose)
                return true
            }
        }
        
        return false
    }
}
