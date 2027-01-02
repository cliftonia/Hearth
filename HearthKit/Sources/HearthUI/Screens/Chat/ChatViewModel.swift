import Foundation
import HearthDomain
import Observation

/// What the chat screen shows: the open conversation, the message being written, and what is under way.
@MainActor
@Observable
final class ChatViewModel {
    // MARK: Conversation

    var conversation: Conversation {
        didSet {
            // Written only when another chat is opened, so that what reads it is not woken by every word of a reply.
            if conversation.id != oldValue.id {
                conversationID = conversation.id
            }
        }
    }
    /// Which chat is open. It changes when another chat is opened, and not as the open one is written to.
    private(set) var conversationID: Conversation.ID

    init() {
        let conversation = Conversation()
        self.conversation = conversation
        conversationID = conversation.id
    }

    var selectedModel: ChatModel?
    /// Whether the user is being asked to agree to have the chat sent to `consentRecipient`.
    var isAskingConsent = false
    /// Whom the user was last asked about. It outlasts the question, whose words must not change as it closes.
    var consentRecipient: CloudRecipientKind?

    // MARK: Composer

    /// The message being written.
    var draft = ""
    /// Photos and files attached to the message being written.
    var pendingImagesJPEG: [Data] = []
    var pendingDocuments: [AttachedDocument] = []
    /// The sent message now back in the composer, if one is being edited.
    var editingMessageID: Message.ID?
    /// The search toggle, for models that cannot ask for a search themselves.
    var isSearchEnabled = false
    var isDictating = false
    /// How far a press on the resting composer has got towards recording, and what it has heard.
    var holdToTalk = HoldToTalk()
    /// How loud the voice is while the composer is held, from 0 to 1.
    var voiceLevel = 0.0
    /// Counts the times holding to talk has left words in the draft. The composer takes the keyboard on each.
    var dictatedDraftCount = 0
    /// Counts the times the chat has been handed back to the user, as when the canvas closes. VoiceOver goes to
    /// the message field on each.
    var focusRequestCount = 0
    /// Whether the sheet for choosing a model, and how hard it thinks, is showing.
    var isModelPickerPresented = false
    /// The menu open in a Mac's chat, if one is.
    var openDropdown: ChatDropdownKind?
    /// Whether the alert for renaming the open chat is showing, and the title being typed into it.
    var isRenamingChat = false
    var chatTitleDraft = ""
    /// Whether the sheet that shows how much of the cloud plan is used is showing.
    var isUsagePresented = false
    /// The saved prompt whose blanks are being asked for; the sheet that asks shows for as long as there is one.
    var promptBlanks: PromptBlanksRequest?
    /// The reply whose versions are set beside each other; the sheet that does so shows for as long as there is one.
    var comparedMessageID: Message.ID?
    /// Whether the list of the chat's bookmarked messages is showing.
    var isBookmarksPresented = false
    /// A message the conversation has been asked to scroll to and mark, by that list or by a search across the
    /// chats; `nil` once it has.
    var scrollRequestID: Message.ID?
    /// Whether a file of the open chat is being made to share, which is when another cannot be asked for.
    var isMakingChatFile = false
    /// The file of the chat that is ready to share; the share sheet shows for as long as there is one.
    var sharedChatFile: URL?
    /// Whether the question that confirms deleting the open chat is showing.
    var isConfirmingDeleteChat = false
    /// Whether what is sent asks for a picture, not for a reply from the chat model.
    var isPictureMode = false
    /// Whether deep research is chosen as the effort for this chat, so that what is sent is researched on the web.
    /// It belongs to the open chat alone: it is not saved, and a new or another chat starts without it.
    var isResearchMode = false
    /// The picture models the server offers, for the menu at the top while pictures are being made. Empty until it answers.
    var pictureModels: [ImageModelKind] = []

    /// Whether there is anything to send: words, a photo or a file.
    var canSend: Bool {
        !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || !pendingImagesJPEG.isEmpty || !pendingDocuments.isEmpty
    }

    // MARK: Reply

    /// How hard the open chat's persona asks models to think, in place of the saved level; `nil` once the user
    /// chooses a level themself, and in a chat whose persona asks for none.
    var chatThinkingLevel: ThinkingLevelKind?
    /// A reply is on its way.
    var isStreaming = false
    /// The reply being read aloud, if one is.
    var speakingMessageID: Message.ID?
    var error: ErrorViewConfiguration?
    /// What the web is being searched for right now, while a reply is on its way.
    var searchingQuery: String?
    /// What the picture server is doing right now, while a picture is on its way.
    var pictureStatus: String?
    /// What research is doing right now, while a report is on its way.
    var researchStatus: String?
    /// What was just remembered, changed or forgotten, shown under the latest reply.
    var memoryNotice: String?
    /// The chats being learned from, so that the menu can say when the open one is.
    var learningChatIDs: Set<Conversation.ID> = []
    /// Questions suggested under the latest reply.
    var followUps: [String] = []

    /// Opens a menu of a Mac's chat, or closes it if it is the one open, as the control it drops from does.
    func toggleDropdown(_ kind: ChatDropdownKind) {
        openDropdown = openDropdown == kind ? nil : kind
    }
}
