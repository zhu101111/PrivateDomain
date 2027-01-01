import Foundation

extension TavernStore {
    func indexGallery() {
        guard workspace.gallery.items.contains(where: { $0.contentHash == nil || $0.needsEmbeddedScan == true }) else { return }
        Task { await fillGalleryMetadata() }
    }

    func fillGalleryMetadata() async {
        let missing = workspace.gallery.items.filter { $0.contentHash == nil || $0.needsEmbeddedScan == true }
        guard !missing.isEmpty else { return }
        var found = [UUID: GalleryMetadata]()
        for item in missing {
            guard !Task.isCancelled else { return }
            if let url = storage.mediaURL(for: item.fileName),
               let info = await GalleryMediaService.shared.metadata(at: url) { found[item.id] = info }
        }
        guard !found.isEmpty else { return }
        var copy = workspace.gallery
        for i in copy.items.indices {
            let item = copy.items[i]
            if item.contentHash == nil || item.needsEmbeddedScan == true { found[item.id]?.apply(to: &copy.items[i]) }
        }
        workspace.gallery = copy
        scheduleSave()
    }

    func rescanAllGalleryPNGs() async -> Int {
        let targets = workspace.gallery.items.filter { $0.fileName.lowercased().hasSuffix(".png") }
        var found = [UUID: GalleryMetadata]()
        for item in targets {
            guard !Task.isCancelled else { return 0 }
            if let url = storage.mediaURL(for: item.fileName),
               let info = await GalleryMediaService.shared.metadata(at: url) { found[item.id] = info }
        }
        var detected = 0
        var copy = workspace.gallery
        for i in copy.items.indices {
            if let info = found[copy.items[i].id] {
                info.apply(to: &copy.items[i])
                if info.hasEmbeddedCard { detected += 1 }
            }
        }
        workspace.gallery = copy
        scheduleSave()
        showToast("重扫完成：识别到 \(detected) 张含角色卡 PNG")
        return detected
    }

    /// Registers existing characters' embedded PNG cards into the gallery so version-card pickers can discover legacy imports.
    func registerCharacterCardPNGsToGallery() async -> Int {
        var existingByFile = Dictionary(uniqueKeysWithValues: workspace.gallery.items.enumerated().map { ($1.fileName, $0) })
        var added = 0
        var galleryCopy = workspace.gallery
        for cIdx in workspace.characters.indices {
            let root = workspace.characters[cIdx]
            let files: [(String, UUID?)] = [(root.avatarFileName, nil)].compactMap { name, slot in name.map { ($0, slot) } }
                + root.versions.compactMap { slot in slot.avatarFileName.map { ($0, slot.id) } }
            for (fileName, slotId) in files where fileName.lowercased().hasSuffix(".png") {
                guard !Task.isCancelled, let url = storage.mediaURL(for: fileName),
                      let info = await GalleryMediaService.shared.metadata(at: url), info.hasEmbeddedCard else { continue }
                let photoId: UUID
                if let gIdx = existingByFile[fileName] {
                    photoId = galleryCopy.items[gIdx].id
                    info.apply(to: &galleryCopy.items[gIdx])
                    if !galleryCopy.items[gIdx].boundCharacterIds.contains(root.id) {
                        galleryCopy.items[gIdx].boundCharacterIds.append(root.id)
                    }
                } else {
                    var photo = GalleryPhoto(fileName: fileName, title: root.displayName, boundCharacterIds: [root.id])
                    info.apply(to: &photo)
                    galleryCopy.items.insert(photo, at: 0)
                    added += 1
                    photoId = photo.id
                    existingByFile = Dictionary(uniqueKeysWithValues: galleryCopy.items.enumerated().map { ($1.fileName, $0) })
                }
                if let slotId, let vIdx = workspace.characters[cIdx].versions.firstIndex(where: { $0.id == slotId }) {
                    workspace.characters[cIdx].versions[vIdx].galleryPhotoId = photoId
                }
            }
        }
        workspace.gallery = galleryCopy
        scheduleSave()
        showToast(added > 0 ? "已补录 \(added) 张含卡 PNG 到美图库" : "没有新增的含卡 PNG 原图")
        return added
    }

    func saveCardAssets(_ parsed: ParsedCharacterImport, existing: [CharacterAssetReference]) -> [CharacterAssetReference] {
        var additions = [CharacterAssetReference]()
        for asset in parsed.extraAssets {
            let alreadySaved = (existing + additions).contains { old in
                guard old.name == asset.name, old.ext == asset.ext,
                      let url = storage.mediaURL(for: old.localFileName) else { return false }
                return (try? Data(contentsOf: url, options: .mappedIfSafe)) == asset.data
            }
            if !alreadySaved, let name = storage.saveMedia(asset.data, preferredExtension: asset.ext) {
                additions.append(CharacterAssetReference(type: asset.type, name: asset.name, ext: asset.ext, localFileName: name))
            }
        }
        return additions
    }

    func insertGalleryPhoto(_ photo: GalleryPhoto) -> Bool {
        guard !isRestoring, !workspace.gallery.items.contains(where: {
            $0.fileName == photo.fileName || (photo.contentHash != nil && $0.contentHash == photo.contentHash)
        }) else { return false }
        workspace.gallery.items.insert(photo, at: 0)
        scheduleSave()
        return true
    }

    func editPhotos(_ ids: Set<UUID>, _ change: (inout GalleryPhoto) -> Void) {
        workspace.gallery.edit(ids, change)
        scheduleSave()
    }

    func deletePhotos(_ ids: Set<UUID>) {
        // Defer physical deletion to the existing reference-aware cleanup after autosave.
        for i in workspace.characters.indices {
            for j in workspace.characters[i].versions.indices {
                if let id = workspace.characters[i].versions[j].galleryPhotoId, ids.contains(id) {
                    workspace.characters[i].versions[j].galleryPhotoId = nil
                }
            }
        }
        workspace.gallery.items.removeAll { ids.contains($0.id) }
        scheduleSave(immediately: true)
    }

    func insertScenePhoto(_ photoID: UUID, in sessionID: UUID, target: SceneTarget) throws {
        guard let s = workspace.sessions.firstIndex(where: { $0.id == sessionID }),
              let m = workspace.sessions[s].messages.firstIndex(where: target.matches),
              workspace.sessions[s].activeBranchMessages().contains(where: target.matches),
              streamingMessageIDs[sessionID] != target.messageID,
              let photo = workspace.gallery.sceneArt(for: characters(for: workspace.sessions[s]).map(\.id))
                .first(where: { $0.id == photoID }), storage.mediaURL(for: photo.fileName) != nil else {
            throw MediaFailure("原消息或图片已更改，请重新选择。")
        }
        let key = String(target.candidate)
        var files = workspace.sessions[s].messages[m].sceneArt[key] ?? []
        files.removeAll { $0 == photo.fileName }
        files.insert(photo.fileName, at: 0)
        workspace.sessions[s].messages[m].sceneArt[key] = files
        scheduleSave(immediately: true)
    }
}
