import SwiftUI
import YTMKit

/// YouTube Music song comments sheet with Top/Newest sorting, pagination, like voting,
/// inline replies, timestamp tap-to-seek, and posting comments when signed in.
struct CommentsSheet: View {
    let song: QueueItem
    let ytm: YTMClient

    @Environment(PlayerEngine.self) private var player
    @Environment(AccountStore.self) private var account
    @Environment(ThemeStore.self) private var theme
    @Environment(\.dismiss) private var dismiss

    @State private var comments: [Comment] = []
    @State private var countText: String?
    @State private var sorts: [CommentSort] = []
    @State private var selectedSortToken: String?
    @State private var createParams: String?
    @State private var continuation: String?
    @State private var isLoading = true
    @State private var isLoadingMore = false
    @State private var loadMoreFailed = false
    @State private var errorMessage: String?
    @State private var actionErrorMessage: String?
    @State private var sortTask: Task<Void, Never>?
    @State private var newCommentText = ""
    @State private var isPosting = false
    @State private var expandedReplies: [String: [Comment]] = [:]
    @State private var loadingReplies: Set<String> = []
    @State private var localVotes: [String: Comment.Vote?] = [:]

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                if isLoading && comments.isEmpty {
                    ProgressView()
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else if let errorMessage, comments.isEmpty {
                    ContentUnavailableView {
                        Label("Couldn't Load Comments", systemImage: "bubble.left.and.exclamationmark.bubble.right")
                    } description: {
                        Text(errorMessage)
                    } actions: {
                        Button("Retry") { Task { await loadInitial() } }
                            .buttonStyle(.borderedProminent)
                    }
                } else if comments.isEmpty {
                    ContentUnavailableView("No Comments", systemImage: "bubble.left.and.bubble.right")
                } else {
                    List {
                        ForEach(comments) { comment in
                            commentRow(comment)
                        }
                        if let token = continuation {
                            HStack {
                                Spacer()
                                if loadMoreFailed {
                                    Button("Retry") {
                                        loadMoreFailed = false
                                        Task { await loadMore() }
                                    }
                                    .buttonStyle(.bordered)
                                } else {
                                    ProgressView()
                                        .task(id: token) { await loadMore() }
                                }
                                Spacer()
                            }
                            .listRowSeparator(.hidden)
                        }
                    }
                    .listStyle(.plain)
                }

                if account.isSignedIn, createParams != nil {
                    Divider()
                    HStack(spacing: 10) {
                        TextField("Add a comment...", text: $newCommentText, axis: .vertical)
                            .lineLimit(1...3)
                            .textFieldStyle(.roundedBorder)

                        Button {
                            Task { await postNewComment() }
                        } label: {
                            if isPosting {
                                ProgressView().controlSize(.small)
                            } else {
                                Image(systemName: "arrow.up.circle.fill")
                                    .font(.title2)
                                    .foregroundStyle(newCommentText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? .secondary : theme.accent)
                            }
                        }
                        .buttonStyle(.plain)
                        .disabled(isPosting || newCommentText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
                    .background(.bar)
                }
            }
            .navigationTitle(countText ?? String(localized: "Comments"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if sorts.count > 1 {
                    ToolbarItem(placement: .topBarLeading) {
                        Menu {
                            ForEach(sorts) { sort in
                                Button {
                                    let previousSort = selectedSortToken
                                    selectedSortToken = sort.token
                                    sortTask?.cancel()
                                    sortTask = Task {
                                        let ok = await loadToken(sort.token, replace: true)
                                        if !ok && !Task.isCancelled {
                                            selectedSortToken = previousSort
                                        }
                                    }
                                } label: {
                                    if selectedSortToken == sort.token {
                                        Label(sort.title, systemImage: "checkmark")
                                    } else {
                                        Text(sort.title)
                                    }
                                }
                            }
                        } label: {
                            Image(systemName: "arrow.up.arrow.down")
                        }
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
            .task(id: song.videoID) {
                await loadInitial()
            }
            .onDisappear {
                sortTask?.cancel()
            }
            .alert("Couldn't Load", isPresented: Binding(
                get: { actionErrorMessage != nil },
                set: { if !$0 { actionErrorMessage = nil } }
            )) {
                Button("OK", role: .cancel) {}
            } message: {
                if let actionErrorMessage {
                    Text(actionErrorMessage)
                }
            }
        }
    }

    private func commentRow(_ comment: Comment) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            commentCard(comment, isReply: false)

            if let replies = expandedReplies[comment.id], !replies.isEmpty {
                VStack(alignment: .leading, spacing: 10) {
                    ForEach(replies) { reply in
                        commentCard(reply, isReply: true)
                    }
                }
                .padding(.leading, 36)
                .padding(.top, 4)
            }
        }
        .padding(.vertical, 4)
    }

    private func commentCard(_ comment: Comment, isReply: Bool) -> some View {
        let currentVote: Comment.Vote? = localVotes.keys.contains(comment.id)
            ? (localVotes[comment.id] ?? nil)
            : comment.vote

        return HStack(alignment: .top, spacing: 10) {
                ArtworkView(url: comment.avatar, isCircular: true, pixelSize: 120)
                    .frame(width: isReply ? 26 : 34, height: isReply ? 26 : 34)

                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 6) {
                        Text(comment.author)
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(comment.isCreator ? theme.accent : .primary)
                            .lineLimit(1)
                        Text(comment.published)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                        if comment.isHearted {
                            Image(systemName: "heart.fill")
                                .font(.caption2)
                                .foregroundStyle(.red)
                        }
                    }

                    if !comment.text.isEmpty {
                        Text(comment.text)
                            .font(.subheadline)
                            .foregroundStyle(.primary)
                            .fixedSize(horizontal: false, vertical: true)
                    }

                    // Quick timestamp seek chips when a comment mentions timestamps like "2:15"
                    if !comment.times.isEmpty {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 6) {
                                ForEach(Array(comment.times.prefix(5).enumerated()), id: \.offset) { _, time in
                                    Button {
                                        guard player.current?.videoID == song.videoID else { return }
                                        player.seek(to: TimeInterval(time.seconds))
                                        dismiss()
                                    } label: {
                                        Text(NeiroTheme.formatTime(TimeInterval(time.seconds)))
                                            .font(.caption2.monospacedDigit().weight(.semibold))
                                            .foregroundStyle(theme.accent)
                                            .padding(.horizontal, 8)
                                            .padding(.vertical, 3)
                                            .background(theme.accent.opacity(0.14), in: Capsule())
                                    }
                                    .buttonStyle(.plain)
                                    .disabled(player.current?.videoID != song.videoID)
                                }
                            }
                        }
                    }

                    HStack(spacing: 14) {
                        if comment.canRate {
                            Button {
                                Task { await toggleLike(comment, currentVote: currentVote) }
                            } label: {
                                HStack(spacing: 4) {
                                    Image(systemName: currentVote == .like ? "hand.thumbsup.fill" : "hand.thumbsup")
                                        .font(.caption)
                                        .foregroundStyle(currentVote == .like ? theme.accent : .secondary)
                                    if let count = (currentVote == .like ? comment.likesWithYours : comment.likes) ?? comment.likes {
                                        Text(count)
                                            .font(.caption2)
                                            .foregroundStyle(.secondary)
                                    }
                                }
                            }
                            .buttonStyle(.plain)
                        } else if let likes = comment.likes {
                            Label(likes, systemImage: "hand.thumbsup")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }

                        if !isReply, let repliesLabel = comment.replies, let token = comment.repliesToken {
                            Button {
                                Task { await toggleReplies(for: comment.id, token: token) }
                            } label: {
                                HStack(spacing: 4) {
                                    if loadingReplies.contains(comment.id) {
                                        ProgressView().controlSize(.mini)
                                    }
                                    Text(expandedReplies[comment.id] != nil ? String(localized: "Hide Replies") : repliesLabel)
                                        .font(.caption.weight(.medium))
                                        .foregroundStyle(theme.accent)
                                }
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.top, 2)
                }
            }
    }

    private func loadInitial() async {
        sortTask?.cancel()
        sortTask = nil
        comments = []
        countText = nil
        sorts = []
        selectedSortToken = nil
        createParams = nil
        continuation = nil
        expandedReplies = [:]
        loadingReplies = []
        localVotes = [:]
        loadMoreFailed = false
        isLoading = true
        errorMessage = nil
        do {
            let wn = try await ytm.watchNext(videoID: song.videoID)
            guard !Task.isCancelled else { return }
            guard let token = wn.commentsToken else {
                comments = []
                isLoading = false
                return
            }
            _ = await loadToken(token, replace: true)
        } catch {
            guard !Task.isCancelled else { return }
            errorMessage = error.localizedDescription
            isLoading = false
        }
    }

    @discardableResult
    private func loadToken(_ token: String, replace: Bool) async -> Bool {
        if replace {
            isLoading = true
            errorMessage = nil
            loadMoreFailed = false
        }
        do {
            let page = try await ytm.comments(token)
            guard !Task.isCancelled else { return false }
            if replace {
                comments = page.comments
                expandedReplies = [:]
                if let c = page.count { countText = c }
                if !page.sorts.isEmpty {
                    sorts = page.sorts
                    selectedSortToken = page.sorts.first(where: \.isSelected)?.token ?? selectedSortToken
                }
                if let params = page.createParams { createParams = params }
            } else {
                let existingIDs = Set(comments.map(\.id))
                comments.append(contentsOf: page.comments.filter { !existingIDs.contains($0.id) })
            }
            continuation = page.continuation
            loadMoreFailed = false
            isLoading = false
            return true
        } catch {
            guard !Task.isCancelled else { return false }
            if replace {
                if comments.isEmpty {
                    errorMessage = error.localizedDescription
                } else {
                    actionErrorMessage = error.localizedDescription
                }
            } else {
                loadMoreFailed = true
            }
            isLoading = false
            return false
        }
    }

    private func loadMore() async {
        guard !isLoadingMore, let token = continuation else { return }
        isLoadingMore = true
        defer { isLoadingMore = false }
        _ = await loadToken(token, replace: false)
    }

    private func toggleReplies(for commentID: String, token: String) async {
        if expandedReplies[commentID] != nil {
            expandedReplies[commentID] = nil
            return
        }
        guard !loadingReplies.contains(commentID) else { return }
        loadingReplies.insert(commentID)
        defer { loadingReplies.remove(commentID) }
        do {
            let page = try await ytm.comments(token)
            guard !Task.isCancelled else { return }
            expandedReplies[commentID] = page.comments
        } catch {
            guard !Task.isCancelled else { return }
            actionErrorMessage = error.localizedDescription
        }
    }

    private func toggleLike(_ comment: Comment, currentVote: Comment.Vote?) async {
        let nextVote: Comment.Vote? = currentVote == .like ? nil : .like
        localVotes[comment.id] = nextVote
        do {
            try await ytm.rate(comment, from: currentVote, to: nextVote)
        } catch {
            localVotes[comment.id] = currentVote
            actionErrorMessage = error.localizedDescription
        }
    }

    private func postNewComment() async {
        let text = newCommentText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, let params = createParams else { return }
        isPosting = true
        defer { isPosting = false }
        do {
            let posted = try await ytm.postComment(text, params: params)
            let fallback = Comment(posted: text, by: account.info?.name ?? String(localized: "You"), avatar: account.info?.photo)
            comments.insert(posted ?? fallback, at: 0)
            newCommentText = ""
        } catch {
            actionErrorMessage = error.localizedDescription
        }
    }
}
