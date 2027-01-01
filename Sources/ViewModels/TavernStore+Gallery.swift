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
