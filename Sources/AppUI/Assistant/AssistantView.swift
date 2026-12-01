import SwiftUI
import DesignSystem
import BackendInterface
import Persistence

struct AssistantView: View {
    @Bindable var model: AppModel
    @Environment(\.studioPalette) private var palette
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @FocusState private var composerFocused: Bool

    private let transcriptWidth: CGFloat = 720

    private var selectedConversation: ConversationRecord? {
        model.conversations.first { $0.id == model.selectedConversationId }
    }

    private var currentModel: String {
        selectedConversation?.model ?? model.claudePreferredModel
    }

    var body: some View {
        GeometryReader { geometry in
            let inset = StudioSpace.columnHorizontalPadding(for: geometry.size.width)
            let compact = geometry.size.width < 640

            VStack(spacing: 0) {
                WorkspaceHeader(
                    title: "Assistant",
                    status: model.features.claudeConfigured ? "Claude connected" : "Claude not configured",
                    statusColor: model.features.claudeConfigured ? palette.success : palette.warning
                ) {
                    if !model.features.claudeConfigured {
                        StudioToolbarButton("Connect Claude", systemImage: "key.fill", isPrimary: true) {
                            model.claudeSetupPresented = true
                        }
                    }
                }
                .padding(.horizontal, inset)
                .padding(.top, StudioSpace.lg)

                rule
                HSplitView {
                    conversationList
                        .frame(minWidth: compact ? 140 : 180, idealWidth: compact ? 160 : 220, maxWidth: 280)
                    chatPane
                        .frame(minWidth: compact ? 240 : 380, maxWidth: .infinity, maxHeight: .infinity)
                }
            }
        }
        .task {
            composerFocused = model.features.claudeConfigured && !model.conversationModelPickerNeeded
            await model.refreshClaudeModels()
        }
        .onChange(of: model.chatBusy) { wasBusy, busy in
            if wasBusy && !busy && !model.conversationModelPickerNeeded {
                composerFocused = true
            }
        }
    }

    private var conversationList: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: StudioSpace.xs) {
                StudioSectionHeader("Conversations")
                Spacer(minLength: 0)
                StudioIconButton(
                    "New conversation",
                    systemImage: "square.and.pencil",
                    isEnabled: model.features.claudeConfigured && !model.chatBusy
                ) {
                    selectConversation(nil)
                    composerFocused = true
                }
            }
            .padding(StudioSpace.md)

            if model.conversations.isEmpty {
                Text("No conversations yet")
                    .font(StudioType.body)
                    .foregroundStyle(palette.textSecondary)
                    .padding(.horizontal, StudioSpace.md)
                Spacer()
            } else {
                List(model.conversations, id: \.id, selection: Binding<String?>(
                    get: { model.selectedConversationId },
                    set: { selectConversation($0) }
                )) { conversation in
                    VStack(alignment: .leading, spacing: StudioSpace.xxs) {
                        Text(conversation.title.isEmpty ? "Untitled conversation" : conversation.title)
                            .font(StudioType.callout)
                            .lineLimit(1)
                        Text(conversation.model)
                            .font(StudioType.caption)
                            .lineLimit(1)
                    }
                    .padding(.vertical, StudioSpace.xxs)
                    .tag(conversation.id)
                }
                .listStyle(.sidebar)
                .scrollContentBackground(.hidden)
            }
        }
        .studioGlassSurface(.sidebar, cornerRadius: 0)
    }

    private var chatPane: some View {
        VStack(spacing: 0) {
            if model.features.claudeConfigured {
                conversationHeader
                rule
                transcript
                composerBar
            } else {
                StudioFeedbackState(
                    .empty,
                    title: "Connect Claude to chat",
                    detail: "Add an Anthropic API key to start sending messages."
                )
                .padding(StudioSpace.lg)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            }
        }
    }

    private var conversationHeader: some View {
        VStack(alignment: .leading, spacing: StudioSpace.sm) {
            let title = selectedConversation.map {
                $0.title.isEmpty ? "Untitled conversation" : $0.title
            } ?? "New conversation"
            StudioSectionHeader(title, subtitle: currentModel.isEmpty ? nil : currentModel)

            if model.conversationModelPickerNeeded {
                modelPickerBanner
            }
        }
        .frame(maxWidth: transcriptWidth, alignment: .leading)
        .frame(maxWidth: .infinity)
        .padding(.horizontal, StudioSpace.lg)
        .padding(.vertical, StudioSpace.md)
    }

    private var transcript: some View {
        let rows = ChatMessagePresentation.rows(from: model.chatMessages)

        return ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: StudioSpace.lg) {
                    if rows.isEmpty && !model.chatBusy {
                        StudioFeedbackState(
                            .empty,
                            title: "No messages yet",
                            detail: "Write a message to start this conversation."
                        )
                    }

                    ForEach(rows) { row in
                        messageRow(row)
                    }

                    if model.chatBusy {
                        loadingRow
                    }

                    Color.clear.frame(height: 0)
                        .id("transcript-end")
                        .accessibilityHidden(true)
                }
                .frame(maxWidth: transcriptWidth, alignment: .leading)
                .frame(maxWidth: .infinity)
                .padding(StudioSpace.lg)
            }
            .onChange(of: rows.last?.id, initial: true) { _, _ in
                scrollToEnd(proxy)
            }
            .onChange(of: model.chatBusy) { _, _ in
                scrollToEnd(proxy)
            }
        }
    }

    private var modelPickerBanner: some View {
        VStack(alignment: .leading, spacing: StudioSpace.xs) {
            Label("Model unavailable for this conversation", systemImage: "exclamationmark.triangle")
                .font(StudioType.callout)
                .foregroundStyle(palette.warning)
            Text("Choose an available Claude model to continue with this history.")
                .font(StudioType.body)
                .foregroundStyle(palette.textSecondary)

            if model.claudeAvailableModels.isEmpty {
                if let note = model.claudeModelsNote {
                    Text(note)
                        .font(StudioType.caption)
                        .foregroundStyle(palette.textSecondary)
                }
                StudioToolbarButton(
                    model.claudeModelsLoading ? "Refreshing models…" : "Refresh models",
                    systemImage: "arrow.clockwise",
                    isEnabled: !model.claudeModelsLoading
                ) {
                    Task { await model.refreshClaudeModels() }
                }
            } else {
                Picker("Conversation model", selection: Binding<String?>(
                    get: { model.claudeAvailableModels.contains(currentModel) ? currentModel : nil },
                    set: { id in
                        if let id {
                            model.updateSelectedConversationModel(id)
                        }
                    }
                )) {
                    if !model.claudeAvailableModels.contains(currentModel) {
                        Text("Select a model").tag(nil as String?)
                    }
                    ForEach(model.claudeAvailableModels, id: \.self) { id in
                        Text(id).tag(Optional(id))
                    }
                }
                .disabled(model.chatBusy)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(StudioSpace.md)
        .studioGlassSurface()
    }

    private var composerBar: some View {
        VStack(alignment: .leading, spacing: StudioSpace.xs) {
            HStack(alignment: .bottom, spacing: StudioSpace.sm) {
                ChatComposerView(
                    text: $model.chatDraft,
                    isEnabled: !model.conversationModelPickerNeeded,
                    isBusy: model.chatBusy,
                    onSend: send
                )
                .frame(height: 76)
                .overlay(alignment: .topLeading) {
                    if model.chatDraft.isEmpty && !model.chatBusy {
                        Text("Message Claude…")
                            .font(StudioType.body)
                            .foregroundStyle(palette.textTertiary)
                            .padding(.top, StudioSpace.xs)
                            .padding(.leading, StudioSpace.sm)
                            .allowsHitTesting(false)
                            .accessibilityHidden(true)
                    }
                }
                .background(palette.bgElevated, in: RoundedRectangle(cornerRadius: StudioRadius.control))
                .overlay {
                    RoundedRectangle(cornerRadius: StudioRadius.control)
                        .strokeBorder(
                            composerFocused ? palette.focusOutline : palette.borderControl,
                            lineWidth: composerFocused ? palette.focusOutlineWidth : StudioSpace.borderWidth
                        )
                        .allowsHitTesting(false)
                }
                .focused($composerFocused)

                StudioToolbarButton(
                    model.chatBusy ? "Sending…" : "Send",
                    systemImage: "arrow.up",
                    isPrimary: true,
                    isEnabled: !model.conversationModelPickerNeeded && ChatComposerKeyPolicy.canSubmit(
                        draft: model.chatDraft,
                        isBusy: model.chatBusy,
                        isComposing: false
                    ),
                    action: send
                )
            }

            Text("Return to send · Shift–Return for a new line")
                .font(StudioType.caption)
                .foregroundStyle(palette.textSecondary)
        }
        .padding(StudioSpace.md)
        .studioGlassSurface(.emphasized)
        .frame(maxWidth: transcriptWidth)
        .frame(maxWidth: .infinity)
        .padding(.horizontal, StudioSpace.lg)
        .padding(.bottom, StudioSpace.md)
    }

    private var loadingRow: some View {
        HStack(spacing: StudioSpace.xs) {
            Group {
                if reduceMotion {
                    Image(systemName: "hourglass")
                } else {
                    ProgressView().controlSize(.small)
                }
            }
            .accessibilityHidden(true)

            Text("Claude is responding…")
                .font(StudioType.body)
        }
        .foregroundStyle(palette.textSecondary)
        .accessibilityElement(children: .combine)
    }

    private func messageRow(_ row: ChatMessagePresentation.Row) -> some View {
        VStack(alignment: .leading, spacing: StudioSpace.xs) {
            Text(label(for: row.kind))
                .font(StudioType.captionEmphasis)
                .foregroundStyle(palette.textSecondary)

            if row.rendersMarkdown {
                MarkdownView(row.text)
            } else {
                Text(row.text)
                    .font(StudioType.caption)
                    .foregroundStyle(palette.textSecondary)
                    .textSelection(.enabled)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(row.rendersMarkdown ? StudioSpace.md : StudioSpace.sm)
        .studioGlassSurface(row.isUser ? .emphasized : .panel)
    }

    private var rule: some View {
        Rectangle().fill(palette.divider).frame(height: StudioSpace.borderWidth)
    }

    private func label(for kind: ChatMessagePresentation.RowKind) -> String {
        switch kind {
        case .user: return "You"
        case .assistant: return "Claude"
        case .toolActivity: return "Tool"
        case .toolResult: return "Tool result"
        }
    }

    private func selectConversation(_ id: String?) {
        guard id != model.selectedConversationId else { return }
        model.selectedConversationId = id
        if let id {
            do {
                model.chatMessages = try model.services.chatMessages(conversationId: id)
            } catch {
                model.chatMessages = []
                model.lastError = error.localizedDescription
            }
        } else {
            model.chatMessages = []
        }
        model.refreshConversationModelAvailability()
    }

    private func send() {
        Task { await model.sendChat() }
    }

    private func scrollToEnd(_ proxy: ScrollViewProxy) {
        StudioMotion.withMotion(reduceMotion, StudioMotion.state) {
            proxy.scrollTo("transcript-end", anchor: .bottom)
        }
    }
}
