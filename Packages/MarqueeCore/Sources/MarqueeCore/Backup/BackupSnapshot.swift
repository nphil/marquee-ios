import Foundation

/// What a backup takes from a device, and how to tell whether anything changed since the last one.
public enum BackupSnapshot {
    /// Every entry the scope covers in a fixed order, with what the other platform can apply.
    public static func make(
        from store: some BackupStore, platform: String, appVersion: String, scope: BackupScope = .phone
    ) throws -> BackupPayload {
        let entries = try store.read().filter(scope.covers).sorted { $0.id < $1.id }
        guard platform == BackupPlatform.ios else { return BackupPayload(platform: platform, appVersion: appVersion, entries: entries) }
        return BackupPayload(
            platform: platform, appVersion: appVersion, entries: entries,
            integrations: BackupScope.integrations(fromPhone: entries), subtitlePresets: BackupScope.subtitlePresets(fromPhone: entries)
        )
    }

    /// A SHA-256 over what is backed up, not over when or by which version, so settings that did not change
    /// need no new file. It hashes secrets, so it is keyed with the backup secret: the copy kept on the
    /// iPhone between launches cannot be used to guess them.
    public static func fingerprint(_ payload: BackupPayload, key: Data) -> Data {
        struct Content: Encodable {
            var entries: [BackupEntry]
            var integrations: BackupIntegrations
        }
        let encoder = BackupContainer.encoder()
        let bytes = (try? encoder.encode(Content(entries: payload.entries, integrations: payload.integrations))) ?? Data()
        return BackupCrypto.sha256(key + bytes)
    }
}
