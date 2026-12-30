import Foundation

/// Feed photo names, storage paths, and merge rules. Image bytes stay in
/// Application Support; posts store a local filename and/or a Storage path.
enum PostPhotos {
    static let bucket = "post-photos"

    /// `{userId}/{postId}.jpg` inside the `post-photos` bucket.
    static func storagePath(userId: String, postId: String) -> String {
        let user = sanitize(userId)
        let post = sanitize(postId)
        return "\(user)/\(post).jpg"
    }

    static func cacheFileName(postId: String) -> String {
        "remote-\(sanitize(postId)).jpg"
    }

    static func isRemotePath(_ value: String) -> Bool {
        value.contains("/") || value.hasPrefix("http://") || value.hasPrefix("https://")
    }

    static func isLocalFileName(_ value: String) -> Bool {
        !value.isEmpty && !isRemotePath(value)
    }

    /// JPEG files start with FF D8 FF. Used before upload so a bad picker payload never leaves the phone.
    static func looksLikeJPEG(_ data: Data) -> Bool {
        guard data.count >= 3 else { return false }
        return data[data.startIndex] == 0xFF
            && data[data.startIndex + 1] == 0xD8
            && data[data.startIndex + 2] == 0xFF
    }

    static func publicObjectURL(base: URL, path: String) -> URL {
        base.appendingPathComponent("storage/v1/object/public")
            .appendingPathComponent(bucket)
            .appendingPathComponent(path)
    }

    static func authenticatedObjectURL(base: URL, path: String) -> URL {
        base.appendingPathComponent("storage/v1/object")
            .appendingPathComponent(bucket)
            .appendingPathComponent(path)
    }

    /// Prefer a file that is actually on this phone, then a cached download, then the remote path.
    static func displayName(localFile: String?, imagePath: String?, postId: String) -> String? {
        if let localFile, isLocalFileName(localFile), fileExists(localFile) {
            return localFile
        }
        let cache = cacheFileName(postId: postId)
        if fileExists(cache) { return cache }
        if let imagePath, !imagePath.isEmpty { return imagePath }
        if let localFile, !localFile.isEmpty { return localFile }
        return nil
    }

    static func fileExists(_ name: String) -> Bool {
        FileManager.default.fileExists(atPath: MediaFiles.fileURL(name).path)
    }

    static func localJPEGData(named name: String?) -> Data? {
        guard let name, isLocalFileName(name) else { return nil }
        return try? Data(contentsOf: MediaFiles.fileURL(name))
    }

    @discardableResult
    static func cacheRemoteJPEG(_ data: Data, postId: String) -> String? {
        guard looksLikeJPEG(data) else { return nil }
        return try? MediaFiles.write(data, name: cacheFileName(postId: postId))
    }

    /// Keep the author's local photo on their own posts, and surface posts that
    /// have not landed in the social feed yet (offline, or publish still in flight).
    static func mergedFeed(
        social: [FeedPost],
        local: [FeedPost],
        hidden: [String] = [],
        blocked: [String] = []
    ) -> [FeedPost] {
        let hiddenSet = Set(hidden)
        let blockedSet = Set(blocked.map(SocialID.normalize))
        let localById = Dictionary(uniqueKeysWithValues: local.map { ($0.id, $0) })
        var seen = Set<String>()
        var result: [FeedPost] = []

        for post in local where post.authorId == "me" {
            if hiddenSet.contains(post.id) { continue }
            if social.contains(where: { $0.id == post.id }) { continue }
            result.append(resolved(post, local: post))
            seen.insert(post.id)
        }

        for post in social {
            if hiddenSet.contains(post.id) || blockedSet.contains(SocialID.normalize(post.authorId)) { continue }
            if seen.contains(post.id) { continue }
            result.append(resolved(post, local: localById[post.id]))
            seen.insert(post.id)
        }
        return result
    }

    static func profilePosts(
        social: [FeedPost],
        local: [FeedPost],
        authorId: String,
        hidden: [String] = [],
        blocked: [String] = []
    ) -> [FeedPost] {
        mergedFeed(social: social, local: local.filter { $0.authorId == authorId || (authorId == "me" && $0.authorId == "me") }, hidden: hidden, blocked: blocked)
            .filter { $0.authorId == authorId || (authorId != "me" && $0.authorId == authorId) }
    }

    static func resolved(_ post: FeedPost, local: FeedPost?) -> FeedPost {
        var next = post
        if next.stats == nil { next.stats = local?.stats }
        if next.imagePath == nil { next.imagePath = local?.imagePath }
        let localFile = local?.image.flatMap { isLocalFileName($0) ? $0 : nil }
            ?? (post.image.flatMap { isLocalFileName($0) ? $0 : nil })
        next.image = displayName(localFile: localFile, imagePath: next.imagePath ?? post.image.flatMap { isRemotePath($0) ? $0 : nil }, postId: post.id)
        return next
    }

    static func missingSchema(_ message: String) -> Bool {
        let text = message.lowercased()
        return text.contains("image_path")
            || text.contains("share_stats")
            || text.contains("post-photos")
            || text.contains("bucket")
            || text.contains("schema cache")
            || text.contains("could not find")
            || (text.contains("column") && text.contains("does not exist"))
    }

    private static func sanitize(_ value: String) -> String {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        let safe = trimmed.replacingOccurrences(of: "/", with: "-")
        return safe.isEmpty ? "unknown" : safe
    }
}
