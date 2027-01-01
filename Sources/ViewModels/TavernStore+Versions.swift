import Foundation

extension TavernStore {
    func resolvedCharacter(id: UUID?, in session: ChatSession?) -> CharacterCard? {
        guard let root = character(for: id) else { return nil }
        return root.resolvedCard(for: session?.lockedSlot(for: root))
    }

    func ownerLabel(for slot: UUID) -> String {
        guard let root = workspace.characters.first(where: { $0.hasSlot(slot) }) else { return "已卸下或删除" }
        return root.slotCount > 1 ? "\(root.displayName) · \(root.label(for: slot))" : root.displayName
    }

    func repairSessionVersions() {
        if workspace.repairVersionLocks() {
            scheduleSave(immediately: true)
            showToast("部分版本已移除，相关对话已回退到当前生效版。")
        }
    }

    private func saveVersionChange(_ notice: String) {
        invalidateDisplayRenderCache()
        scheduleSave(immediately: true)
        showToast(notice)
    }

    func activateVersion(_ slot: UUID, for id: UUID, syncAvatar: Bool) {
        guard let i = workspace.characters.firstIndex(where: { $0.id == id }) else { return }
        var card = workspace.characters[i]
        guard card.hasSlot(slot) else { return }
        card.pinnedAvatarFileName = syncAvatar ? nil : card.resolvedCard().avatarFileName
        card.syncAvatarOnVersionSwitch = syncAvatar
        card.activeVersionId = slot == id ? nil : slot
        card.updatedAt = Date()
        workspace.characters[i] = card
        saveVersionChange("「\(card.activeLabel)」已生效，旧对话保持原版本。")
    }

    func switchSessionVersion(_ slot: UUID, characterId: UUID, sessionId: UUID) {
        guard !isGeneratingSessionIds.contains(sessionId) else {
            showToast("请等待当前回复完成。", isError: true)
            return
        }
        guard let i = workspace.sessions.firstIndex(where: { $0.id == sessionId }),
              workspace.sessions[i].characterIds.contains(characterId),
              let root = character(for: characterId), root.hasSlot(slot) else { return }
        workspace.sessions[i].lock(root, to: slot)
        saveVersionChange("仅本对话切换至「\(root.label(for: slot))」，历史消息保持不变。")
    }

    func setGalleryAvatar(_ photo: GalleryPhoto, for id: UUID) {
        guard let i = workspace.characters.firstIndex(where: { $0.id == id }) else { return }
        workspace.characters[i].syncAvatarOnVersionSwitch = false
        workspace.characters[i].pinnedAvatarFileName = photo.fileName
        saveVersionChange("已设为角色头像。")
    }

    func renameVersion(_ slot: UUID, for id: UUID, label: String) {
        let clean = label.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty, let i = workspace.characters.firstIndex(where: { $0.id == id }),
              let j = workspace.characters[i].versions.firstIndex(where: { $0.id == slot }) else { return }
        workspace.characters[i].versions[j].label = clean
        saveVersionChange("已更新版本名称。")
    }

    func removeVersion(_ slot: UUID, for id: UUID) {
        guard let i = workspace.characters.firstIndex(where: { $0.id == id }),
              let j = workspace.characters[i].versions.firstIndex(where: { $0.id == slot }) else { return }
        var root = workspace.characters[i]
        let active = root.activeSlotID == slot
        let removed = root.versions.remove(at: j)
        if active { root.activeVersionId = j > 0 ? root.versions[j - 1].id : nil }
        root.updatedAt = Date()
        workspace.characters[i] = root
        if let photoId = removed.galleryPhotoId {
            let name = "\(root.displayName) · \(removed.label)"
            workspace.gallery.edit([photoId]) { if !$0.formerCharacterNames.contains(name) { $0.formerCharacterNames.append(name) } }
        }
        let repaired = workspace.repairVersionLocks()
        let notice = active || repaired ? "已回退到「\(root.activeLabel)」。" : ""
        saveVersionChange("已卸下「\(removed.label)」，原图保留。\(notice)")
    }

    @discardableResult
    func mountVersion(photoId: UUID, characterId: UUID, label: String = "", activate: Bool = false) async throws -> UUID {
        guard let photo = workspace.gallery.items.first(where: { $0.id == photoId }), photo.hasEmbeddedCard,
              let url = storage.mediaURL(for: photo.fileName) else { throw MediaFailure("请选择含角色卡的 PNG 原图。") }
        let parsed = try await GalleryMediaService.shared.readCard(at: url)
        guard !isRestoring, let current = workspace.gallery.items.first(where: { $0.id == photoId }),
              current.fileName == photo.fileName, let root = character(for: characterId) else {
            throw MediaFailure("角色或原图已更改，请重新选择。")
        }
        let slot = attachVersion(parsed, photo: current, to: root, label: label)
        if activate { activateVersion(slot, for: characterId, syncAvatar: root.syncAvatarOnVersionSwitch) }
        return slot
    }

    @discardableResult
    func attachVersion(_ parsed: ParsedCharacterImport, photo: GalleryPhoto, to root: CharacterCard, label: String = "") -> UUID {
        guard let i = workspace.characters.firstIndex(where: { $0.id == root.id }) else { return root.id }
        workspace.gallery.edit([photo.id]) {
            if !$0.boundCharacterIds.contains(root.id) { $0.boundCharacterIds.append(root.id) }
        }
        if root.avatarFileName == photo.fileName && root.sourceFormat.hasPrefix("png(") {
            scheduleSave()
            return root.id
        }
        if let old = root.slot(for: photo) {
            scheduleSave()
            return old.id
        }
        let slot = UUID()
        let preferred = [label, photo.title, parsed.character.characterVersion, parsed.character.name]
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.first { !$0.isEmpty } ?? "新版"
        var title = preferred
        var number = 2
        while title == root.label(for: root.id) || root.versions.contains(where: { $0.label == title }) {
            title = "\(preferred) \(number)"
            number += 1
        }
        var snapshot = parsed.character.baseSnapshot
        snapshot.id = root.id
        snapshot.avatarFileName = photo.fileName
        snapshot.boundLorebookIds = []
        snapshot.embeddedLorebookId = nil
        if var book = parsed.embeddedLorebook {
            book.id = UUID()
            book.isGlobalActive = false
            workspace.lorebooks.insert(book, at: 0)
            snapshot.embeddedLorebookId = book.id
            snapshot.boundLorebookIds = [book.id]
        }
        // Use the slot UUID for ownership so an unmounted script never becomes global.
        let scripts = parsed.embeddedRegexScripts.map { original -> RegexScript in
            var script = original
            script.id = UUID()
            script.ownerCharacterId = slot
            script.groupName = "\(root.displayName) · \(title) · 专属正则"
            return script
        }
        workspace.regexScripts.insert(contentsOf: scripts, at: 0)
        snapshot.embeddedRegexIds = scripts.map(\.id)
        workspace.characters[i].versions.append(CharacterCardVersion(id: slot, label: title, galleryPhotoId: photo.id,
                                                                      avatarFileName: photo.fileName, snapshot: snapshot))
        workspace.characters[i].updatedAt = Date()
        invalidateDisplayRenderCache()
        scheduleSave(immediately: true)
        return slot
    }
}
