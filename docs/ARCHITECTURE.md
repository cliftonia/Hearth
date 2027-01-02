# Architecture

Hearth is a thin app target around a local Swift package, `HearthKit`. The package is split into four
modules, and each may import only the ones beneath it.

```
App/            The @main entry point and the App Intent. Builds one AppCoordinator and shows its root view.

HearthUI        Coordinator, Presenters, ViewModels, SwiftUI views, design system   @MainActor
   │
HearthDomain    Models, Interactors, Stores, DataProviders, Transformers             Sendable
   │
HearthData      Services and DTOs: Ollama, SearXNG, Kokoro, ComfyUI, the hub, files, Keychain, audio, speech,
                camera, notifications                                                Sendable
   │
HearthCore      Tagged identifiers, logging
```

CI enforces the direction (`.github/workflows/ci.yml`, "Layers only import downwards"):

- Domain, Data and Core never import SwiftUI, UIKit or HearthUI.
- Data and Core never import HearthDomain.
- HearthUI never imports HearthData. It reaches the data layer only through the domain.

## The roles

The pattern is MVVMP+C: Model, View, ViewModel, Presenter and Coordinator.

| Role | What it is here | Example |
|---|---|---|
| **Model** | An immutable, `Sendable` value type in the domain. Changed by making a copy (`updating(...)`). | `Conversation`, `Project`, `Message`, `ServerSettings` |
| **View** | A SwiftUI view that holds its Presenter, reads the ViewModel and calls `...Action` methods. No logic beyond layout. | `ChatView` |
| **ViewModel** | An `@Observable`, `@MainActor` class of plain state for one screen. No logic beyond small derived values. | `ChatViewModel` |
| **ViewConfiguration** | An immutable `Hashable` struct of display-ready values for one component. | `ErrorViewConfiguration`, `SidebarRowViewConfiguration` |
| **Presenter** | A `@MainActor` class that owns the ViewModel, handles the View's actions, catches errors, and asks the coordinator for navigation through a weak delegate. | `ChatPresenter` |
| **Coordinator** | `AppCoordinator`. Builds every Presenter, conforms to their delegate protocols in extensions, and changes the `AppRouter`. | `AppCoordinator` |
| **Store** | An `@Observable`, `@MainActor` class of state shared by more than one screen, with `private(set)` properties and methods that change them. | `SettingsStore`, `ConversationStore`, `ProjectStore`, `MemoryStore`, `TaskStore`, `ProfileStore`, `ModelStore`, `CloudUsageStore`, `MeaningSearchStore` |
| **Interactor** | A concrete `Sendable` class that carries out a piece of business logic through the providers it is given. | `ChatInteractor`, `ResearchInteractor`, `SpeechInteractor`, `ProjectInteractor`, `EraseInteractor` |
| **DataProvider** | A struct of `@Sendable` closures, a "protocol witness", with a `.live()` version that calls the services. Tests pass their own closures. Conversations and projects share one generic `SavedItemDataProvider`, named for each by a typealias. | `ChatDataProvider`, `ProjectDataProvider`, `DictationProvider`, `CameraProvider`, `NotificationProvider` |
| **Transformer** | Pure logic from one value to another, with no state beyond what it is fed. | `MarkdownTransformer`, `PromptBuilder`, `SentenceChunker`, `ReplyNotificationPlanner`, `ResearchSourceSelector`, `CanvasExtractor` |
| **Service / DTO** | The data layer: a service makes the request or touches the device, a DTO is the shape on the wire. | `OllamaService`, `OllamaChatRequestDTO` |

Rule of thumb for state: if two screens need it, it is a Store; if one screen needs it, it is that
screen's ViewModel; if it is only handed to a component to draw, it is a ViewConfiguration.

## How a screen is wired

```
            builds, sets delegate = self
AppCoordinator ───────────────────────────▶ Presenter ──owns──▶ ViewModel
      ▲                                      ▲    │                 │
      │  delegate call                       │    │ interactors,    │ observed
      │  (navigation)                action   │    ▼ stores          ▼
      └──────────────────────────────────────┴── View ◀─────────────┘
```

1. `HearthApp` builds `AppDependencies.live(defaults:)` and one `AppCoordinator`.
2. The coordinator's initialiser builds every Presenter, passing each only what it needs: stores,
   interactors and closures. One Presenter never holds another; where the voice screen needs the chat
   to run a turn, it is given a closure.
3. The coordinator sets itself as each Presenter's delegate. A Presenter that wants to go somewhere
   calls its delegate (`chatPresenterDidRequestSettings`), and the coordinator changes the `AppRouter`.
4. `RootView` reads the router and presents what it says: the sidebar beside the chat or in a drawer,
   Settings and the project sheets as sheets (on a Mac, Settings in a window of their own), the canvas beside the
   chat or as a sheet, the voice conversation as a full-screen cover, and the lock over everything.
5. A View takes its Presenter, reads `presenter.viewModel`, and turns each tap into
   `presenter.somethingAction()`, inside a `Task` when the action is `async`.

Errors follow the layers. The data layer throws what it gets, the domain gives the error a meaning
where one is needed (`ChatError`, `SpeechError`), and the Presenter catches it, logs it through
`os.Logger` and sets `viewModel.error` to an `ErrorViewConfiguration`. Only supplementary work, such as
suggesting follow-up questions or naming a chat, fails silently.

## Where things live

```
App/
  HearthApp.swift               The entry point; reads the starting addresses from Info.plist
  StartVoiceIntent.swift        "Start Voice Conversation" for Siri, Shortcuts and the Action button

Widgets/                        The widget extension: shortcuts that open `hearth://new` and `hearth://voice`
Watch/                          The Apple Watch app: a spoken conversation carried to the models by the phone
Share/                          The share extension: writes what is shared into the app group's inbox and says it is waiting
                                in the composer; the app takes the inbox in each time it comes to the front

HearthKit/Sources/HearthUI/
  AppCoordinator.swift          Builds and connects the screens (+Projects: where the project sheets lead; +Canvas:
                                opening and closing the canvas)
  AppRouter.swift               What is presented besides the chat, and closing it all to reach the chat
  AppDependencies.swift         Everything the screens are built from, and its live version
  AppDependencies+Sources.swift Where the data comes from: the servers and files, or the simulator's screenshot stand-ins
  AppDefaults.swift             The addresses the app starts with
  Sync/                         SyncScheduler (when to sync, one at a time) and SyncHooks (what sync asks of the chat)
  Screens/
    Root/                       RootView, DrawerContainer, SettingsWindowRoot (the Mac's settings window and how the
                                settings are presented)
    Chat/                       ChatView, ChatPresenter (+Replying, +Pictures, +Research, +Editing, +Export, +FollowUps, +Menu, +Greeting,
                                +Notifications, +Sync, +Usage, +Voice, +Canvas, +Jump), ChatViewModel
      Components/               The header, a message, the composer and the other sections of the chat, and the cloud
                                plan's usage: UsageRingButton, UsageSheet, UsageWording
      Attachments/              The camera, and loading photos and files
    Sidebar/                    SidebarView (+Projects, +Tags, +Menu, +Search, +Folds), SidebarPresenter (+Projects, +Tags, +Search), SidebarViewModel, SidebarFolds, its configurations, ConversationGrouper
    Project/                    ProjectView, ProjectPresenter, ProjectViewModel: the sheet that makes or edits a project
    ProjectPicker/              ProjectPickerView, ProjectPickerPresenter, ProjectPickerViewModel: the sheet that files a chat
    Tags/                       TagsView, TagsPresenter, TagsViewModel: the sheet that adds and removes a chat's tags
    Settings/                   SettingsView (the list), SettingsSections, SettingsPresenter (+Servers, +Status, +Profile,
                                +Notifications, +Sync, +CloudUsage, +MeaningSearch), SettingsViewModel, SettingsPageKind (the pushed pages and the rows that
                                open them), SettingsCard, and the pages: ProfileSection, MemoryPage, WebSearchPage, MeaningSearchPage, VoicePage,
                                PicturesPage, NotificationsPage, ServersPage (with CloudKeyField, the key for asking about the
                                cloud plan), SyncPage
    Tasks/                      ScheduledTasksView (the page), ScheduledTaskEditorView, TaskSheets (the editor and the
                                needs-sync notice over the chat), ScheduledTasksPresenter, ScheduledTasksViewModel,
                                TaskScheduleFormatter
    Voice/                      VoiceView, VoicePresenter (+Camera), VoiceViewModel, VoiceOrb, VoiceControls, and the
                                camera's card: VoiceCameraCard, CameraPreviewSurface, VoiceCameraLayout
    Canvas/                     CanvasView, CanvasPresenter, CanvasViewModel, CanvasCodeSection, CanvasWebPreview (the
                                locked-down web view) and CanvasLayout (how a wide screen is shared)
    Lock/                       LockView, LockPresenter, LockViewModel, LockWindowController, UnlockWording
  Components/                   Views shared between screens that know about the domain: Markdown, the error configuration
  DesignSystem/
    Tokens/                     HearthColor, HearthFont, HearthSpacing, HearthRadius, HearthSize, HearthShadow
    Components/                 HearthMark, IconButton, GlassCircleButton, OptionChip, Hairline, Avatar, PermissionNotice,
                                SheetHeader, Haptics and the surface modifiers
  Extensions/                   How domain values are named and shown: AppearanceKind, CanvasKind, EffortChoiceKind,
                                ImageModelKind, ThinkingLevelKind
  Localization/                 Every user-facing string: Strings.swift and its Strings+Topic.swift extensions
  Platform/                     Thin wrappers over the system: the keyboard, the theme set on the windows (InterfaceStyle),
                                a window's scene and its smallest size on a Mac (WindowScene), the settings window
                                (SettingsWindow),
                                background time, BackgroundRefresh (asking
                                the system to wake the app for a sync), SharedInbox (what the share extension left in
                                the app group), and sharing a chat as a file: ChatFileExporter (printing and keeping the
                                file), WebPagePDF (a page printed as a PDF) and ShareSheetAnchor (where the share sheet opens)
  Resources/                    Localizable.xcstrings

HearthKit/Sources/HearthDomain/
  Models/  Interactors/  Stores/  DataProviders/  Transformers/

HearthKit/Sources/HearthData/
  Services/  DTOs/

HearthKit/Sources/HearthCore/
  Tagged.swift  Logger+Core.swift

HearthKit/Tests/
  HearthDataTests/  HearthDomainTests/  HearthUITests/

Spec/                           Test vectors shared with the Android app and the hub (see "Kept in step with Android")
```

Every screen folder but `Root/` has the same three files, `XView.swift`, `XPresenter.swift` and `XViewModel.swift`,
with the screen's own sections and helpers beside them. `Root/` holds only the views that lay the screens out, which
read the `AppRouter` and need no Presenter of their own. A long Presenter is split by subject into
`XPresenter+Subject.swift` extensions.

## Projects

A `Project` gathers chats around one subject: a name, instructions, and reference files reduced to their text.
A `Conversation` points at its project through `projectID`; the project knows nothing of its chats.
The project itself keeps only a light record of each file (`ProjectDocument`); the texts are files of their own.

- **Saved** by `ProjectStore` through `ProjectDataProvider`, one JSON file each in a `Projects` folder beside
  `Conversations`. A failed write is rolled back and rethrown, as in `ConversationStore`.
- **Where a chat belongs is the conversation store's to decide** once the chat has been saved
  (`ConversationStore.setProject`), exactly as its pin is, so a copy held open in the chat cannot undo a move
  made from the list. A chat not yet saved carries its project in the open copy until its first save.
  `Conversation.updating(project:)` takes a `ProjectMembership` (`.project(id)` or `.noProject`), because a `nil`
  argument there already means "keep".
- **Deleting a project keeps its chats.** `ProjectInteractor.delete` first takes every chat out of the project
  and only then deletes it, so no chat is left pointing at a project that is gone. The texts of its files go
  with it.
- **Reference files.** A project may hold any number. `DocumentLoader` reads what the picker hands over: a PDF
  page by page through PDFKit, RTF through `NSAttributedString`, a web page through `HTMLTextTransformer` (no
  WebKit, nothing fetched), and everything else, Markdown, code, JSON, XML and CSV among it, as plain text through
  `FileTextReader`. Word documents are not read: iOS has no reader for them. `FileTextReader` takes UTF-8, UTF-16
  and UTF-32 by their marks and UTF-16 without a mark by where its empty bytes fall; any NUL byte, or more than a
  tenth control bytes, and the file is refused as not text. What is left is read as UTF-8. Where it is not
  wholly UTF-8, the bytes that belong to no well-formed sequence are counted, and the well-formed sequences of
  more than one byte (`UTF8Count`): with at least one such sequence and stray bytes × 100 ≤ all bytes, it is
  UTF-8 with a little damage and each stray byte becomes U+FFFD; with no such sequence it is Windows-1252, read by the
  app's own table (`FileTextReader.windows1252`), in which the five bytes the encoding leaves empty (0x81, 0x8D,
  0x8F, 0x90, 0x9D) are the control characters of their own numbers, as on Android: Foundation refuses a text
  that holds one, and the whole file is no longer read as Latin-1 for it; anything else is refused as not text. Another older encoding, Windows-1251 say, is not
  told apart: it is read as Western nonsense, or refused where two of its bytes happen to be UTF-8.
  Every text taken in then has its line ends made line feeds (`FileTextReader.normalisingLineEnds`, in
  `checked`): each CR LF becomes LF, then each CR left becomes LF, before the text is trimmed, checked for
  being empty, counted and fingerprinted, because CR LF is one character to Swift and no line end to the
  cutter. Texts already kept, and texts that come by sync, are never rewritten; the cutter gives for them what
  it always gave, and no longer counts the whole of a long line each time round. A PDF with no text on any
  page is refused as scanned (nothing is recognised from pictures), an empty file as empty, and a text over
  5,000,000 characters as too long: a PDF is read a page at a time and no further than the page at which the
  pages' characters together pass that (`FileTextReader.pageTexts`). The sheet names each file refused and
  why. The pages of a PDF travel inside its text: each page is followed by a form feed (`DocumentPages`), so a
  text with a form feed in it is a file with pages, on every device the project syncs to, with no change to the
  wire.
- **Where the texts are kept.** `ProjectDocumentProvider` keeps each text as
  `Application Support/ProjectDocuments/<project>/<document>.txt`, UTF-8, backed up with the rest, and read only
  when a turn, a sync or a reading for search by meaning needs it. `ProjectDocument` is what the project's own
  JSON keeps: the file's identifier and name, its length in characters and words, its pages if it has them, and
  the fingerprint of its text. `ProjectStore.save(_:adding:)` writes the texts of new files before the project
  that lists them, and removes those of files no longer listed only after. The sheet saves a project it makes
  under one identifier however often the save is tried, so a failed save leaves no folder behind, and leaves
  out of what it saves any file that was not added in it and whose text is no longer kept, as when another
  device removed the file while the sheet was open. A project saved by an earlier build,
  with the texts inside it, is moved on the first read (`ProjectDocumentMigration`): every text is written to
  its file and only then is the project saved again without them, so a move stopped part-way loses nothing and
  is finished by the next launch; such a project is not shown for the launch in which its move failed. That
  reading is then said not to be whole (`ProjectsNotAllReadError`, which carries the projects that were read):
  `ProjectStore.load` lists them and passes the error on, `ChatPresenter.loadSavedData` answers `false`, the
  projects are not said to be read (`onProjectsLoaded`), and `SyncScheduler.appDidLoad(isComplete:)` syncs
  nothing until a later reading is whole, a background refresh's included. Otherwise a copy of the hidden project
  from another device would be taken for a new one and written over the file that still holds its texts. The
  same holds when the chats or the memories cannot be read.
- **On the wire nothing changed.** `SyncInteractor` reads the texts back to build the same body as before,
  `documents[{id, name, text}]`, and takes a body apart the same way; a text whose record did not change is not
  written again, where "did not change" means the record is the same and the text is kept and can be read: a
  file listed without its text is written afresh from the next copy that comes. A project one of whose texts
  cannot be read is not sent at all, rather than sent as though the file were empty (`ProjectStore.files(of:)`),
  while a chat is still given the files that can be read (`readableFiles(of:)`). A text counts as read only if
  it is whole (`ProjectStore.wholeText`, in `ProjectStore+Files`): as long as the file's record says, or failing
  that of the record's fingerprint, since how many characters a text counts as can change with the system's
  Unicode tables. One that is empty or cut short, as the power going while it was written can leave it, is so
  never shown, quoted or synced as the file's text, and the next copy from another device writes it afresh.
- **One change at a time.** `ProjectStore.save`, `delete`, `deleteAll`, `applyRemote` and `deleteRemote` each wait
  on files being written, and are made one after another in the order asked for (`ChangeQueue`): a copy from
  another device still being written when the user saves an edit is finished first and the edit is then made to
  it, where it would otherwise finish afterwards and write over the edit, or leave a file listed without its
  text.
- **Too large for the hub.** A project over the hub's 20 MB is refused as before, stays on the device, and its
  sheet says so. One whose files are plainly over it (`isPlainlyTooLargeToSync`: more characters than the hub
  takes bytes) is not read or built to find that out. Either is noted in the journal at its version
  (`SyncJournal.refused`, read as `SyncStore.tooLarge`), so that it is not built and sent again until it changes,
  at this launch or a later one, and as kept here (`SyncJournal.keptHere`). Both go when the hub takes the
  project, when it is deleted here and when sync is reset; a change of hub forgets the versions refused, since
  the next hub is asked afresh, and keeps the projects kept here. **Such a project never takes the hub's copy**: what the hub holds of it is an older, smaller
  version, so a received version of it, a deletion included, however new, is neither applied nor carried out
  (`SyncInteractor.keepsLocalCopy`); only its stamp is noted. The copy here goes to the hub when it next fits
  and is the newer.
- **In the prompt**, `PromptBuilder` (`PromptBuilder+Project`) adds the project's name and instructions to the
  system message after the user's own standing instructions, then its files, each quoted between markers made
  up afresh for the turn and described as material, never instructions. The files share one allowance of
  60,000 characters. Files that fit it are given whole. Longer ones are given as the passages nearest in meaning
  to the question where search by meaning can tell them (see Document passages and citations), and are otherwise
  searched by their words: `PassageFinder` cuts them into
  passages, scores each by the words it shares with the user's last two messages (BM25, so it matches words, not
  meanings, and needs no model or server), and the best that fit are quoted in the order they stand, with `[…]`
  where text was left out. When nothing in the question matches, the files are taken in order instead and the
  model is told which was cut short and which left out. A long file attached to a message is searched the same
  way, by what was typed with it. `Spec/vectors/passages.json` holds both apps to the same choice.
- **Room for the chat.** A server left to itself gives a local model about 4,000 tokens and drops what does not
  fit. `ContextRoom` estimates what each request needs and asks for the smallest of five sizes, 8k to 128k, that
  holds it (`options.num_ctx`), never more than the model can take, and nothing at all for a cloud model or one
  whose own settings fix a size. `ContextRoomCache` asks the server about each model once and keeps to the largest
  size used, so the side requests for a title or follow-ups do not make the server load the model afresh.
- **Memory** is read in a project's chats as in any other, and never in a private one. Because reference files
  are text the user did not type, a project that has any closes the memory tools for its chats, just as a file
  attached to a message does; a project with instructions alone leaves them open.
- **On screen**, `SidebarPresenter` lists the projects above the dated groups and narrows the list to one
  (`SidebarViewModel.selectedProjectID`); `ConversationGrouper` does the filtering and stays pure. The two
  sheets are presented from `AppRouter.projectSheet`, one value for both so that the picker can give way to the
  sheet that makes a project.

## Tags

A chat can carry tags: short labels the user makes up, several to a chat. They are `Conversation.tags`, an array of
strings in the order they were added. There is no list of tags anywhere else: a tag exists for as long as some
chat carries it, and `ConversationStore.tags` reads the tags in use, each with its count, off the chats.

- **The rule** is `TagRule`, pure, tested by `TagRuleTests` and held to `Spec/vectors/tag_rule.json`, which the
  Android app reads too. Every step is said in Unicode scalars and their properties, never in a language's own
  idea of a letter or an order, so that both apps can do the same. What is typed is cut at each comma and line
  break (LF, CR, U+2028, U+2029). Of each part: every control and format scalar (general category Cc or Cf) is
  taken out, NUL and the scalars that turn the writing round among them, save those that are white space and the
  two joiners U+200C and U+200D, which emoji and some scripts need; the letters are composed (NFC); each run of
  white space (Unicode White_Space, a tab and a no-break space included) is made one space and those at the ends
  go; every `#` and space before the tag is dropped; the whole characters that fit `maximumLength` (24) scalars are
  kept, so an emoji of several scalars is never cut in two; and the space the cut left at the end goes. Nothing
  left is no tag. Doing it again to a tag changes nothing, so tags already saved stand as they are.
- **The same tag.** Two tags are the same when their keys are equal (`TagRule.key`): each scalar replaced by its
  lowercase where that is one scalar, with no regard to its neighbours or to any language, so a capital sigma is
  the same sigma wherever it stands and never a final one; U+0130, whose lowercase is two scalars, is left as it
  is; and the whole composed again (NFC). Case does not count and accents do. A chat carries at most
  `maximumCount` (8), none twice. A tag typed that some chat already carries is added in that chat's spelling.
  `Conversation` puts whatever it is given through `TagRule.cleaned`, so tags read from disk or from another
  device always stand to the rule.
- **The tags in use** (`TagRule.counts`) are in the order of their keys compared scalar by scalar
  (`TagRule.isOrdered`): not as the device's language sorts, which Android could not reproduce, and not by UTF-16
  units. Where chats spell a tag in different cases, as two devices may before they sync, it is shown in the
  spelling that comes first compared the same way. `ConversationStore.tags` counts them once for the chats as
  they stand and keeps the count until `conversations` changes (`tagsInUse`), since the chat list asks several
  times each time it is drawn and at each letter typed.
- **Saved and synced** as an optional `tags` array, left out when empty, in the chat's file and in its synced body
  (`ConversationBodyDTO.tags`). `ConversationStore.addTags` and `removeTag` stamp the chat as a rename does: its
  `modifiedAt` advances, sync is told, and `updatedAt`, which orders the list, is left alone. A change that
  changes nothing writes nothing. `save` keeps the tags the store holds, as it keeps the pin and the project, so
  the open chat's own copy cannot undo them. A private chat is given none. A build from before tags keeps the
  field among the body's unknown fields and sends it back (`SyncUnknownFieldsDTO`), and once updated reads it
  into the chat (`SyncInteractor.adoptKnownFields`, in `SyncInteractor+Adoption`). A chat that was given tags of
  its own before that reading carries both, its own first and then the kept ones it lacks, up to eight, and that
  joining is a change made here, stamped and sent. A chat that changed while its kept fields were being put
  together is left as it was changed and read at the next run (its `modifiedAt` is looked at again after the
  wait).
- **Writes of one chat keep their order.** A write is handed to the file system away from the main actor, so of a
  rename and then a tag the second could reach the disk first. `ItemWriteOrder` has each write or deletion of a
  chat wait for the one asked for before it, of that chat alone; `ConversationStore` puts every write through it
  (`SavedItemDataProvider.keep`/`erase`, and the `in:` argument of `write`, `remove` and `removeAll`), a copy
  from another device included. Nothing is kept of a chat whose writes are done. The list is always changed before
  the file is written, for a copy from another device too, so a change made while a write is under way builds on
  it; and a write that fails puts the old copy back only if the chat has not been changed since.
- **The sheet** (`Screens/Tags`, presented as `ProjectSheetKind.tags`) is opened by "Tags…" in a chat's menu in the
  list and in the open chat's own menu, through each presenter's `tagsAction` closure, which the coordinator sets.
  The item is left out for a private chat and, in the open chat's menu, for a chat not yet saved. A field adds a
  tag on Return, and a comma typed ends one. The field is cut in the same turn as the change to it
  (`TagsPresenter.draftChangedAction`, which is not `async`, gives back what was finished and leaves what follows
  the last comma), and only the saving waits (`addAction`), so letters typed meanwhile are never written over.
  Beneath the field every tag in use is a row with its count, ticked where the chat carries it. Which rows there
  are and their order are settled as the sheet opens (`TagsViewModel.listedTags`): the chat's own first, then the
  rest, each in the order of the tags in use. A tag typed that was not listed is put first; a row whose tag no
  chat carries any longer stays where it is, unticked, with no chats, until the sheet closes, so no row moves or
  goes from under a finger. Each change is saved as it is made. At eight tags the field and the rows the chat
  does not carry are disabled. Done, Escape and a swipe down first add a tag that was typed and not entered
  (`closeAction`, `dismissedAction`). Done waits for every change still being saved, and if one cannot be the
  sheet stays open with what was typed. A swipe cannot be held back, so a sheet swiped away comes back the same way
  (`tagsPresenterDidFailAfterDismissal`), unless another sheet has come up since. A sheet
  whose chat has gone, deleted on another device say, closes.
- **In the chat list** (`SidebarView+Tags`, `SidebarPresenter+Tags`) the tags stand under a heading that folds and
  is remembered as the projects' is (`SidebarFoldKind.tags`), left out while no chat carries a tag and while a
  project's chats are listed. While searching, only the tags whose key holds the key of what was typed are
  listed. A tap on a tag lists its chats alone under a row that names it and lets it go; a
  tap on the same tag lets it go too. `SidebarPresenter.selectedTag` is read against the tags in use, so the list
  goes back to every chat once the last chat with the tag loses it. Choosing a project lets the tag go: the list
  is narrowed by one or the other. A chat's row is read out with its first two tags and does not show them.
- **Searching.** A chat's tags together are one more text in `ChatSearchIndex`, weighted twice a message
  (`tagWeight`) where a title is weighted three times, so a chat found by a tag ranks below one found by its
  title and above one found in a message. A chat found by a tag is given with that tag (`ChatSearchResult.tag`),
  and with its best message too where a message answers. The list shows the message, which a tap jumps to, and
  the tag as the chat's line only where no message was found. Where no word is found, a chat with a message
  that holds what was typed, or one of whose tags begins with it, is listed too, the message looked for first.
  While a tag's chats are listed only they are searched: the search is given every chat and told the tag
  (`ChatSearchScope`), as it is told the project, so the chats are not read again when a tag is chosen or let
  go. Tags are not read for searching by meaning.
- **Elsewhere.** An imported chat has none; the shared Markdown, web page and PDF leave them out; deleting a chat
  or erasing everything takes its tags with it; the watch does not read chats and knows nothing of them.

## Cloud usage

While a cloud model is chosen and a key for asking is saved, a ring in the chat's bar shows how much of the cloud
plan is used, and opens a sheet with the rest.

- **Asked of the service itself**, not through the user's own server: `CloudUsageService` sends
  `GET /api/balance` and `GET /api/usage?range=7d` with the key in the `Authorization` header, and the flat
  `CloudUsageDTOs` are the answers. A 401 or 403 means the key was refused, a 429 that the service was asked too
  often (`CloudUsageError`).
- **In the app's terms**, `CloudUsage` holds a session and a weekly `Limit`, an `Allowance` in money, credit bought and
  the `Week`'s totals, each optional. The service says how much is left; the app shows how much is used, kept from 0
  to 100. The ring shows the fullest of them (`mostUsedPercent`), in the danger colour from
  `CloudUsage.nearlySpentPercent`.
- **`CloudUsageStore`** is shared by the bar, the sheet and the settings. It asks no more than once a minute, or once
  in fifteen seconds when the user asks, and not at all without a key. The chat asks as the ring appears, after each
  reply, and as the sheet opens (`ChatPresenter+Usage`); the settings ask once a key is saved.
- **The key** is typed on the servers page (`CloudKeyField`, `SettingsPresenter+CloudUsage`), kept in the Keychain
  only (`CloudUsageProvider.live`), never read back into the page and never synced. Erasing everything forgets it.
- **`UsageWording`** writes moments, shares, money and counts for the sheet, and is pure, so it is tested without a
  screen.

## Searching for news

A search server's news engines are often out of order, and answer with stories years old. So for a question about the
news `SearchDataProvider.news` asks the news category and, at the same time, the general web for the last week.
`NewsSelector` keeps only dated stories of the last two weeks that share a word with the question, and takes one from
each list in turn. Either may fail; the web at any time is asked only when both found nothing.

## A release build

`Release` is built from `Config/Release.xcconfig`, which blanks every server address and the default model whatever
`Local.xcconfig` holds. The app target's last build phase runs `Tools/check_release.py` on a release: it fails if an
address or model is set, if a private value from `Local.xcconfig` is found in any file of the app, if there is no
privacy policy address, or if the app or an extension lacks its `PrivacyInfo.xcprivacy`. A debug build, as installed on
one's own devices, keeps the addresses.

## Cloud providers

Beside the user's own server, a model can be reached at a cloud provider with the user's own key: OpenAI, Google
Gemini, OpenRouter, Anthropic, or any service that speaks the OpenAI chat format at an address the user gives
(`CloudProviderKind`). A chat with such a model goes from the device straight to that provider.

- **One seam.** The interactors ask `ChatDataProvider` for a turn and do not know who answers. `ChatRouter` picks a
  `ChatTransport` (a struct of closures) by the model: `.ollama` for the server's models, `.openAICompatible` for
  OpenAI, Gemini, OpenRouter and the custom provider, `.anthropic` for the Messages API. Each has its own service and
  DTOs in `HearthData` (`OpenAIChatService`, `AnthropicService`) and maps to and from the app's `ChatRequest` and
  `ChatDelta` in its own `ChatTransport+….swift`.
- **The model's identifier says where it is found.** `ModelAddress` is the one place that builds and reads it: a
  provider's model is `provider::name` (`openai::gpt-x`), a server's model is its name as before. It is saved and
  synced as the same `modelId` string.
- **A chat is never moved to a provider by itself.** `ModelFallbackRule` settles the model when none is chosen or
  the one chosen is not listed (`ChatPresenter.selectAvailableModel`, opening a chat, a new chat, Tidy memories).
  The model wanted is the chat's own, and for a chat without one the default; it is chosen wherever it is listed.
  When it is not listed, whether it was the server's (the server is down) or a provider's (the provider was
  removed, or is one this version does not know), only a model on the user's own server may stand in: the server
  model chosen at that moment, then the default if it is the server's, then the server's first. With no server
  model, no model is chosen, the usual error shows, and sending says "no model". With no model ever chosen, the
  server's first is taken, and a provider's first only when no chat server is set at all.
- **Nothing leaves before the user agrees.** `CloudConsent` keeps, on the device only, which recipients
  (`CloudRecipientKind`: each provider, and the service behind the server's own cloud models) chats may be sent to.
  `ChatRouter.route` is the one way to any model, and throws `ChatError.consentNeeded` for a recipient not agreed to,
  whoever asks: a chat, voice, the watch, or a request made beside a chat. The chat asks first (`asksConsent`), before
  anything is cleared, and goes on with what was asked once the user allows it. It is asked once for each recipient,
  and again after a key is removed, the custom provider moves, or everything is erased.
- **The keys** are kept in the Keychain only, one item for each provider (`CloudKeyVault` over `KeychainService`:
  this device only, never synchronised), and held in code as an `APIKey`, which shows nothing of itself when
  printed, described or reflected and cannot be encoded. A key is sent in the provider's own header and nowhere
  else, over a session that keeps no cache or cookies and follows no redirects (`URLSession.hearthCloud`).
  `CloudAddressPolicy` allows HTTPS to anywhere and plain HTTP only to the user's own machine or network, for the
  custom provider; nothing is sent to an address it refuses. Erasing everything forgets every key. A key is
  printable ASCII with no spaces, or it is refused; its last four characters are shown only of a key of twenty
  characters or more.
- **Plain HTTP** is allowed to: an address that is loopback, private, link-local or carrier-grade (the tailnet's
  range); a name of one word; a name ending `.local` or `.ts.net`. These are exactly what `App/Info.plist` lets
  be reached without encryption (`NSAllowsLocalNetworking`, and the exception for `ts.net`), and a test reads the
  plist to keep the two in step: an ending is added here only with an exception there. A host the system would
  read as a number (`inet_aton`: hex, octal, one to four parts) is judged as the address it stands for, and an
  IPv4 address carried in IPv6 (`::ffff:a.b.c.d`, `64:ff9b::`) as the IPv4 address it is. A URL with a user name
  or password in it is refused whatever its scheme.
- **Keys do not outlive the app.** The Keychain is not emptied when the app is deleted, so `CloudInstallMarker`
  (a mark in the user defaults, which are) tells a first launch, on which every cloud key found is forgotten
  before any is used. Setting the custom provider up where there was none forgets a key found for it, as does a
  change of its scheme, host or port. Its name, address and key are checked together and saved together
  (`CloudProviderStore.saveCustom(name:address:key:)`), so a refused key leaves nothing saved.
- **A key that cannot be read is not "no key".** While the device has not been unlocked the Keychain gives
  nothing up. The store then marks the provider `CloudFailureKind.keyUnreadable`, the settings say so, and
  `CloudProviderDataProvider.endpoint(for:)` throws it, so the custom provider is never asked without the key
  saved for it. The keys are read again each time the app comes to the front (`ChatPresenter.rereadCloudKeysAction`).
- **`CloudProviderStore`** holds how each provider stands: the last characters of its key, the models it listed and
  why the last asking failed. `ModelStore.models` is the server's models followed by the providers'. The lists are
  asked for when the settings open, when the page is pulled and by Test; the chat asks only providers that have not
  answered yet.
- **Tools.** A provider's model known to call tools (`ChatModel.canUseTools`) is offered the same ones as a server's:
  it searches by itself and keeps memories, under the same rules. Known are OpenAI's, Gemini's and Anthropic's own,
  and those OpenRouter lists so. The custom provider's are not, and keep the search toggle. OpenAI is asked through
  its Responses API (`ChatTransport+OpenAIResponses.swift`), since its newest models call no tools through chat
  completions. A result goes back in plain words as the user's message, saying that the user did not write it
  (`PromptMessage.forCloud`), and not as each provider's own signed form of call and result.
- **Effort.** OpenRouter's and Anthropic's lists say which models think. OpenAI's and Gemini's do not, so
  `CloudEffort` knows them by name, and which levels each family takes: one it lacks is refused. Off is sent as
  `none` where a model can stop, and as the least level it has where it cannot.
- **What a cloud model is not given.** Ollama's own options are not sent. Pictures are still made by the picture server, and scheduled tasks
  still run on the hub with the server's models.
- **What a cloud model is given** is everything a reply is built from: the messages, the instructions, the
  profile, the memories, the persona, attached files and pictures, a project's files, search results and research
  notes. The settings page says so (`Strings.cloudProvidersFooter`).
- **Side requests** (a title, follow-up questions, a summary, Learn from this chat, Tidy memories) follow
  `SideRequestRule`: for a chat held with a cloud model they go to a model on the user's server when one is set,
  and to the cloud model only when no chat server is set. Of the server's models, one the server runs itself comes
  first (the default if it is one), and one it passes on to a remote host (`:cloud`) only when it runs none. When
  the server lists no model the request is not made.
- **When a chat is summarised** is judged by what the chat's own model can take in; the summary is written by the
  side-request model (`ChatInteractor.contextCheckpoint(for:model:writer:settings:)`), and one request for a
  summary carries no more than half of what the smaller of the two takes (`ChatCompactor.plan`).
- **The stream** of a reply (`URLSession.cloudEvents`) is split into lines at the line feed alone, a carriage
  return before it dropped: U+2028, U+2029 and U+0085 inside the JSON are part of the words. A line past about a
  megabyte (`ServerSentLineBuffer.maximumLength`) is refused. An answer under a status of success that holds no
  line of `data:` at all (plain JSON, a web page, nothing) is `HTTPError.invalidResponse`, shown as the provider
  not being reached, and not an empty reply. A reply cut short (`stop_reason` `max_tokens` or `refusal`) is not
  marked, since the app has nowhere yet to say that a reply was cut off.
- **What a model can do** is said only where its list says it. A model listed by name alone (OpenAI, Gemini, most
  custom services, any entry without `architecture` or `capabilities`) is `ChatModel.undescribed`: pictures may be
  sent to it, and no picker claims "Sees pictures" for it (`isKnownToSee`). Such a model with `embed` in its name
  is left out of the list. An OpenRouter model whose list entry has `reasoning.mandatory: true` is sent no
  `reasoning` at all when thinking is Off, since it refuses `effort: "none"`.
- **Names that would read alike** are told apart where a model is chosen (`ModelNamer`, `ChatPresenter.modelLabels`):
  two models of different sources with one short name are shown as `name · Source`, and two of one source by the
  whole of their names.
- **The settings pages** are `CloudProvidersPage` and `CloudProviderPage`, driven by `SettingsPresenter+CloudProviders`.
  The key is typed into a `SecureField`; once saved only "Key saved" and its last four characters are shown.
- **The watch** lists the models through the phone by those names, and chooses one by its full identifier
  (`WatchStatus.modelIDs`, `WatchRequest.chooseModel(name:id:)`), so a cloud model chosen on the phone answers the
  watch like any other. A watch whose app is older sends the name alone, which is matched to the names it was given.

## The chat's bars

The header floats over the head of the conversation and the composer, under any error, over its foot
(`.floatingTopBar`, `.floatingBottomBar`), so replies scroll on beneath both and stop clear of them only at their
ends. iOS 26 softens what passes beneath with the system's scroll edge; earlier systems fade it into the paper. A
chat opens at its latest reply, and when the keyboard rises or the composer grows a line the end of the conversation
rises with it. On a Mac a new chat's composer rests in the middle of the window, lifted there by padding beneath it.

## Searching the chats

The chat list's search field ranks the chats by the words typed and shows, beneath each chat found in a message, a
line of that message. Choosing one opens the chat at the message.

- **Off the main actor.** `SidebarPresenter+Search` waits for the typing to pause (`searchDelay`, 200 ms, through an
  injected `SidebarSearch.sleep`), cancels the search before, and asks `ChatSearchInteractor`, an actor. It reads the
  chats into a `ChatSearchIndex` once for each state of the store, in a task of its own that a keystroke does not
  cancel and that overlapping searches share, keeps it in memory while no chat's stamp changes and gives it up when
  the field is cleared. Nothing is written to disk. The view runs the search again whenever
  `SidebarPresenter.searchKey` changes; while the list is out of sight (`isOnScreen`) nothing is searched. Until the
  first search answers, the list and its folded sections stay as they were.
- **What is read.** Each title, each chat's tags together and each message of the thread on screen is one text; versions set aside, other
  attempts at a reply, reasoning, pictures and files are not read, so a message found is one the chat shows. At most
  20,000 characters of a message and 16 MB of message text in all are read, the most lately active chats first;
  chats beyond that are found by title. Private, imported and task chats are searched as any other, and while a
  project's chats are being looked at only they are found.
- **The words** (`ChatSearchWords`) are runs of letters and digits, compared without case, accents or width; each
  Chinese character or kana is a word of its own. A word typed matches any word that begins with it (a single
  character only itself). A single plain letter or digit is left out when anything else was typed, and of the rest
  the commonest words (`PassageFinder.commonWords`) are left out unless they are all there is. At most eight are used.
- **The order.** Every text is scored with `WordRanking`, the same BM25 sum `PassageFinder` uses. Chats are listed
  by how many of the words they hold anywhere, then by three times the title's score plus twice the tags' plus the
  best message's, then by `updatedAt`, newest first. A run of two or more Chinese or Japanese characters typed together must be in the
  chat's title or in one of its messages as that run. At most 100 are listed.
- **As typed.** When that finds no chat, the chats whose title or thread on screen holds what was typed as it stands
  (folded the same way) are listed, newest first, each with the first message that holds it: this finds part of a
  word, symbols, emoji, and writing with no spaces between words.
- **The line** (`ChatSearchSnippet`) is the message without Markdown's marks (`MarkdownPlainText`) on one line, from
  the first word that begins within 12 characters before the first match, for at most 120 characters, ended between
  words, with `…` where something was left out, and the places of the matches for showing them stronger.
- **Going to the message** is the one request bookmarks make (`ChatPresenter+Jump`: `jumpAction(to:)`, carried out by
  `MessageJump`). `openAction(_:at:)` opens the chat and then asks for the message, which does nothing if the message
  has gone from the thread meanwhile.

## Searching by meaning

Switched on in Settings, the search field also finds chats that are about what was typed when they share no word
with it: "holiday ideas" finds a chat about where to travel in summer. They are listed under **Related**, beneath the
chats the words found, each with the line of its nearest message, and open at that message. It is off until the
user switches it on, and needs an embedding model on the chat server.

- **The vectors come from the user's own server.** `OllamaService.embed` posts `{"model", "input": [texts]}` to
  `/api/embed` and reads `{"embeddings"}`, sixteen messages to a request (`MeaningSearchInteractor.batchSize`).
  `EmbeddingModelRule` offers only models the server runs itself that say they make embeddings or are named for it,
  and `allows` is asked again before every request: nothing is ever sent to a model whose name ends in `:cloud` or
  `-cloud`, or to a cloud provider's (`provider::name`).
- **Task prefixes.** Some models were taught to be told what a text is for. `EmbeddingModelRule.prefixes(for:)`
  is the whole table, by how the model's name begins, case ignored: `nomic-embed-text` puts `search_query: `
  before what is typed and `search_document: ` before each message; `mxbai-embed-large` puts `Represent this
  sentence for searching relevant passages: ` before what is typed and nothing before a message; every other
  model gets nothing. The prefix is not part of a message's fingerprint or of its 2,000 characters.
- **What is read.** One vector for each message of the thread on screen: its words through `MarkdownPlainText` on
  one line, the first 2,000 characters (`MeaningIndex.text(of:)`). Messages under 10 characters are left out, and
  private chats are never read; one that becomes private is let go of. Titles are not read.
- **The index** (`MeaningIndex`) keeps each vector at length one as a signed byte for each number, so that how alike
  two are is a sum of products, worked out a chat at a time with `vDSP`. It holds no words: vectors, identifiers,
  each chat's stamp and for each message a fingerprint of its words. Its file (`MeaningIndex+File`, laid out at the
  top of that file) is bytes under `Application Support/MeaningIndex`, left out of backups, with the model's name,
  the vector length and the server at its head: about 0.8 MB for a thousand messages at 768 numbers. It is never
  synced or exported. The server is a number, never the address: the fingerprint (`MeaningVector.server`, the
  messages' FNV-1a) of the chat server's address exactly as the server is asked at it. Another model, another
  server or vectors of another length throw the index away and everything is read again
  (`MeaningIndex.isMadeBy`, asked in `MeaningSearchInteractor.currentIndex`); so does a file that begins `HMI1`,
  whose vectors were made without prefixes, or `HMI2`, the layout before `HMI3`, which did not say its server.
  Another address for the chat server still deletes the files as its field is left
  (`SettingsPresenter.serverAddressesEditedAction`).
- **Kept current by stamp**, as the search by words is. `MeaningSearchStore.refresh` starts a reading at low
  priority when the saved chats have loaded, each time the app comes forward, after each search, when a turn
  ends (`ChatPresenter.onTurnEnded`, a picture's turn among them), when a ChatGPT export has been brought in,
  when sync has taken in chats another device changed, and when the setting changes; one reading runs at a time.
  `MeaningSearchInteractor.update` reads only chats whose `modifiedAt` is not the one kept, the most lately active
  first, and of those sends only the messages whose fingerprint changed; chats that have gone are dropped.
- **What must be so before anything is read** (`MeaningSearchStore.canRead`, asked by `refresh` and again before
  every pass, the one after the five-second wait too), in this order: the saved chats have been read; it is
  switched on with a server and a model; the address is settled; nothing was erased; the device is not in Low
  Power Mode. *The chats*: `ChatPresenter.loadSavedData` tells the store `chatsLoaded` only when the chats could
  be read, and `projectsLoaded` only when the projects could; until then the chats look as if there were none,
  and a reading would let go of everything read before. The files' pass is skipped until `projectsLoaded` for
  the same reason. *The address*: the settings keep an address half typed when the app is left in the middle of
  it, and such an address may be someone else's server. The store keeps the address last acted on
  (`addressActedOn`): set by `settingsLoaded` as the stores are put together, and first thing by
  `settingsChanged` and `clear`, which the settings call once the address field is left. While the address as
  it stands is another, nothing is read, `related` gives nothing and sends nothing, and the passages of a
  project's files are chosen by words.
- **When the file is written** (`MeaningSearchInteractor.isSaveDue`). After each chat, once five thousand
  messages are unwritten (`saveInterval`) or anything at all has been unwritten for a minute (`saveDelay`); at
  the end of a pass if anything is; and when the app goes to the background (`MeaningSearchStore.saveNow` to
  `saveUnsaved`). The count and the time are the interactor's, the time from the `now` it is given. Clearing,
  and an index thrown away for another model or server, put the count back to nothing.
- **What stops a reading, and what only passes a chat over** (`MeaningSearchInteractor+Reading`). Before each
  chat, and before each request after a chat's first, it asks three things. Was it cancelled: it stops. Is the
  chat still in the list and not private, by the list as it is now: if not the chat is not sent, and is let go
  of. That is asked once more after the chat's last answer, where anything was sent: of a chat that went or
  became private while the server was answering, which for a short chat is its only request, nothing is kept.
  Is a reply being written (`ChatViewModel.isStreaming`) or the device in Low Power Mode: it ends as paused,
  and the store waits five seconds and looks again, or in Low Power Mode does not wait at all and leaves it to
  the next `refresh`, which begins nothing while the mode is on. A request that fails with a `URLError`, the
  server not being reached, stops the reading without a word, and the next one goes on from there. Any other
  failure, a refusal by status or an answer that cannot be read, passes over that chat alone: it is remembered
  with its stamp, in memory only, and not asked about again until it changes or the app is launched again; three
  such chats one after another (`failureLimit`) stop the reading until the next. A chat broken off part-way
  keeps the vectors made by then under `MeaningIndex.unfinishedStamp`, so only the rest is asked for next time.
  Another model chosen while a reading runs cancels it (`settingsChanged`), and the index begun for the new
  model starts a new generation, so nothing the old reading still brings is kept. Erasing everything stops the
  reading, forgets any that was owed, and lets none begin until the settings are next changed.
- **Searching.** `SidebarPresenter+Search` shows what the words found exactly as before, then asks
  `SidebarSearch.related` in the same task, so a search typed over is cancelled and shows nothing. The query is
  embedded in one request, which is given eight seconds (`queryTimeout`); every vector read
  is scored; the best message of each chat counts, if it stands out (`MeaningIndex.cut`): its score must be above
  the mean score of every message read, in whatever chat, by 0.12, and above 0.3. Where fewer than 20 messages
  have been read a mean says nothing, and the score must only be above 0.5. The numbers were chosen by trial
  against a real server. The 20 nearest chats are given. Chats the words found are left out, the project being looked at is kept
  to, and less than two characters are not searched for. With the setting off, nothing read yet or the server not
  answering there is simply no Related group; "No chats found" is held back while the related chats are awaited
  (`SidebarViewModel.isRelatedPending`).
- **Settings.** `MeaningSearchPage` has the switch, the choice of model from the server's list, shown once it is
  switched on, "1,240 of 3,010 messages read" and Clear. The two values are fields of `ServerSettings`.
  Switching it off deletes the index, and so does erasing everything (`EraseInteractor` asks `MeaningSearchStore.erase`, before the chats go and again
  once the settings have).

## Document passages and citations

A project whose files are together longer than the prompt's 60,000 characters cannot be given whole. While search
by meaning is on and has read the files, each turn is given the passages nearest in meaning to what is being
asked; in every other case it is given what `PassageFinder` finds by words, exactly as before.

- **Passages.** `DocumentPassage.all(of:)` cuts a file with `PassageFinder.passages(of:)`, the same 1,200
  characters ending at a line where they can, so a passage found by meaning is one the search by words would
  weigh. Each knows its file, its place counting from one, and for a paged file the page its first word is on
  (`DocumentPages.pages(of:)`).
- **The index** (`PassageIndex`) is the chats' index over again: the same vectors of length one as signed bytes
  (`MeaningVector`, shared by both), the same fingerprint, the same model, prefixes, batches of sixteen and rule
  for waiting, and the same counting of clearings, all in `MeaningSearchInteractor` (`+Documents`). Its file,
  `passages.bin` beside `index.bin` under `Application Support/MeaningIndex` (`PassageIndex+File`, laid out at
  the top of that file, beginning `HPI2`), is left out of backups and never synced. Its head says the model and
  the server as the chats' does, and one made by another model or on another server is thrown away with it; a
  file that begins `HPI1`, which did not say its server, is read as none. For each file it keeps the
  fingerprint of the text, how many passages it has, and the vectors of those read so far, from the first; no
  words and no names.
- **What is read, and when.** Only the files of projects over the allowance
  (`MeaningSearchStore.Documents`), after the chats in the same background pass, a file at a time. A file whose
  fingerprint is the one kept is not read again; one broken off goes on from the passage it stopped at.
  Nothing is read, and no file let go of, before the saved projects have been read
  (`MeaningSearchStore.projectsLoaded`). After each answer the file is asked about once more
  (`DocumentHooks.isWanted`): of one removed from its project meanwhile nothing is kept and nothing more is
  sent. `passages.bin` is written under the chats' rule, asked after each request and not each file, since one
  book is many minutes' reading, and with the chats' file when the app goes to the background. The
  project sheet shows each file's state from `MeaningSearchStore.documentProgress`: "Waiting to be read",
  "Reading… 120 of 480 passages", "Ready".
- **What clears it.** Everything that deletes the chats' index deletes this one with it, since
  `MeaningSearchDataProvider.delete` removes both files: switching search by meaning off, Clear, another model,
  another address for the chat server, and erasing everything. Removing a file from a project, or deleting the
  project, lets go of that file's passages alone (`ProjectStore.onDocumentsChange` to
  `MeaningSearchStore.documentsChanged`).
- **Finding** (`MeaningSearchInteractor.nearestPassages`). `ChatInteractor.projectFiles(for:)` asks before the
  prompt is built. The question is the user's last two messages (`PromptBuilder.question`), on one line, its
  first 2,000 characters, embedded in one request given the same eight seconds. Unless every file of the project
  is wholly read at its present fingerprint the answer is "cannot tell". Passages scoring over a low fixed floor
  are taken nearest first, up to `PassageIndex.candidateLimit`, and fitted to the allowance (`PassageIndex.fit`):
  while more than one file has passages to give, none fills more than half of it, and room left over goes to
  those passed over. There is no cut against the mean as there is for chats. The numbers stand together at the
  top of `PassageIndex`. Whenever the answer is "cannot tell", the setting off, a file not read, the server slow
  or failing, the server's address not the one last acted on, nothing near, the turn is handed the whole texts and `PromptBuilder` searches them by words.
- **Citing.** Passages found by meaning are numbered in the system message, on from any web results found before
  the reply, each as `[n] Reference file "name", page 12:` or `, passage 3:` over its fenced text, and the model
  is asked to mark what it takes as `[n]`. Web results the model then asks for are numbered on from the
  passages, so a number is one thing. When the reply is finished, `DocumentCitations` reads the numbers it cites
  (`ResearchCitationTransformer.citedNumbers`), keeps those that are passages and drops the rest, and
  `ChatInteractor` reports them as `.documentSources`. A spoken reply is given the passages and not asked to
  cite. A reply stopped part-way keeps none.
- **Kept with the reply.** `Message.documentSources` (and each `ReplyVersion`'s) holds, for each, its number,
  the file's identifier and name, its page or place, and the first 200 characters of the passage on one line.
  On the wire it is the optional message field `documentSources`, apart from `sources`; an app that does not
  know it keeps it as an unknown field and hands it back. `ReplyFilesSection` lists them under the reply, "From
  your files:", as `book.pdf, p. 12` or `notes.txt, passage 3`; a tap opens the passage, cut again from the file
  as it is kept (`ProjectStore.citedPassage`, through `CitedPassageReader`), or the kept beginning with a line
  that says why (`CitedPassageKind`): "This file is no longer in the project…" when no project lists the file or
  its text cannot be read whole, and "This passage was not found in the file as it is now. This is how it
  began." when the file is there and the passage at that place does not begin as the cited one did, as after the
  file changed or when the reply was written on a device that cuts the text at other places. Both exporters
  list them under the web sources, which for such a reply are listed without numbers: the passages took some
  of the numbers the reply cites, so a web source's place in the list is not the number it was cited by.

## The Mac window

A Mac's window is arranged as desktop chat apps are, and an iPhone or iPad never sees it: every difference hangs on
`MacWindow.isUsed`, or on `#if targetEnvironment(macCatalyst)` where a modifier must not exist elsewhere.

- **The chat list** (`SidebarView+Mac`) has rows in place of the brand. New chat, filled as the chosen chat is, and
  Search, with the search field beneath it, stay above the list. Projects and Scheduled tasks head the list and scroll
  with it, so that the projects open directly beneath their own row: that row is the projects' heading, folds them as
  the heading does elsewhere (`SidebarFolds`), and makes the first project while there is none. Scheduled tasks asks the
  coordinator (`sidebarPresenterDidRequestTasks`), which opens the settings on their tasks page, bringing the settings
  window forward if it is already open.
- **Its foot** is the user's own row under a hairline, in place of the floating buttons: a badge with the first letter of
  the nickname, or else of the full name (`AccountRowViewConfiguration`), the name, and the server's dot. It opens the
  settings and is read as the settings button is. The list ends above it, so nothing is hidden beneath it.
- **A new chat** (`ChatPresenter.isNewChat`) shows the mark and the greeting on one line over a composer that is always
  opened out, with a field two lines high. Beneath that card `ChatOptionsRow` chooses the project the chat begins in
  (`ChatPresenter.chooseProjectAction`, which files the open chat without clearing what is written in it), and holds the
  model chip and the cloud usage ring, which on a Mac never stand in the composer or the header. Holding the field
  to talk is for a composer at rest, so a new chat on a Mac dictates by its microphone button.
- **A chat that has begun** keeps its composer one row high whether or not it is being written in: it reads "Reply",
  and only the cursor shows that it holds the keyboard. The same row beneath it holds the model chip and the ring,
  and at its leading end a line saying that what is answered may be wrong.
- **The header** (`ChatHeader+Mac`) is one flat row over a hairline, lifted into the room the window keeps for its
  title so that it stands level with the window's own buttons, and clear of them while the chat list is put away:
  the chat list's button, the chat's name with its menu and what marks it, and at the far end the private switch
  until the chat begins and Share from then on.
- **Return** sends and Shift-Return starts a new line. A Mac's field takes Return for itself, so the line break it
  leaves is taken back (`ComposerReturnKey.isLineBreakTyped`) and Shift is asked after (`Keyboard.isShiftHeld`).
- **The menus** of the model chip and the project chooser are the app's own (`Dropdown`), as the plus button's is
  on every device, since a Mac's menus show neither symbols nor ticks. `ChatViewModel.openDropdown` says which is open, `RootView` draws it
  over the whole window, and it drops beneath its control wherever there is room, opening upwards only beneath a
  composer at the foot of the window.
- **Its screenshot** is taken from a debug build launched with `-HearthScreenshots YES`, which on a Mac as in the
  simulator shows the README's sample data in place of what is saved.
- **The model picker** is `ModelDropdown`, hung from `ModelChip`, not a sheet: the server's models with a tick on
  the one chosen, then the effort and the cloud's models, each a row that turns the menu to its own list.

## Deep research

Research answers one question with a report written from pages the app searched for and read. It is a turn like
any other: it runs with the chat's selected model, streams into a reply, and is saved in the conversation.

- **Switched on, beside the effort.** Research is a switch behind the + button (`AttachmentChoiceKind.research`)
  and the last entry of the model sheet's Effort menu, beneath the thinking levels, both shown where there is a
  search address. Both are the one `isResearchMode`, so a change in either shows in the other. The menu is one
  choice at a time: choosing research leaves no level ticked, and choosing a level switches research off. Research is never a thinking level and is
  never sent to the model as one: while it is on, the model thinks at the level last chosen. `EffortChoiceKind` names what the next message is given,
  `.thinking(ThinkingLevelKind)` or `.research`, for the composer's chip. A thinking level is saved for every chat
  (`ServerSettings.thinkingLevel`); research is only `ChatViewModel.isResearchMode`, which belongs to the open
  chat, is not saved, and is cleared by a new chat, by opening another chat and by picture mode, as switching it
  on clears picture mode.
- **The + menu** is the app's own (`Dropdown`) on every device: the camera where there is one, the photo library
  and files, a new project, then a picture to make, then More, which leads to a task to schedule and the switches,
  each with its symbol and a tick when on; the first rows are few so that the menu stands clear of the keyboard.
  Photo library opens the system's picker, which needs no leave to read the library. From a composer at the foot
  of the screen it opens upwards and lies over the composer, its lower and leading edges on the composer's own,
  and stops short of the status bar.
- **The run** is `ResearchInteractor.run`, a stream of events, built on the same `ChatDataProvider` and
  `SearchDataProvider` as a reply, so requests go to the same model through the same service and pages are read
  through `PageService` and its `PageAddressPolicy`. In order: plan (one request), search each query, choose the
  pages, read them a few at a time, take notes on each (one request a page), ask once whether anything important is
  missing (one request) and, if so, search, read and note once more, then write (one streamed request).
- **What is pure** sits in transformers: `ResearchQueryParser` reads queries out of JSON, fenced JSON, objects or
  plain lines, and falls back to the question; `ResearchSourceSelector` drops repeats by normalised address, lets
  the searches take turns and caps the pages from one site; `ResearchPromptBuilder` words each request and fences
  page text and notes between markers made up for the run; `ResearchCitationTransformer` turns every citation into
  a plain `[n]`, removes any number with no source behind it, and cuts the sources to those cited, renumbered in
  order. Citations inside code and the text of links are left alone.
- **Bounds** are the constants of `ResearchLimits`: queries, sources, sources from one site, pages fetched at once,
  note requests at once, the wait for a page, characters read from a page, characters of one page's notes, and
  characters of notes handed to the writer.
- **What stops it.** A search or a page that fails is passed over. With nothing to write from it throws a
  `ResearchError` that says which step came to nothing (`searchFailed`, `nothingFound`, `nothingReadable`,
  `nothingRelevant`) and no report is written. The model failing on one page loses that page; failing on all of
  them is the chat server's error. Stopping cancels the task the stream runs in, and with it every fetch and
  request under way, since all of them are child tasks of it.
- **Kept** as an ordinary reply whose `Message.isResearch` is set, with the report as its text and the cited pages
  as its `sources`, so "Try again" researches again whatever effort is then chosen, keeping the earlier report as
  a version. A report stopped part of the way is kept as far as it got, tidied in the same way. The sources close
  memory for the rest of the conversation, as any web search does, and research itself reads no memories.
- **On screen**, `ChatPresenter+Research` shows each step as a line under the reply (`ChatViewModel.researchStatus`)
  and `ResearchSourcesSection` lists the sources under a finished report by number, title and site. An ordinary reply that searched lists
  its first few sources as links (`ReplySourcesSection`), and every reply with sources has a button beside its
  actions that opens them all in a sheet. Each source's mark is its site's icon, which `SiteIconProvider` fetches
  from the site once (`PageService.fetchIcon`, under the same public-address rules as a page) and keeps among the
  caches; it is asked for only while page reading is on, erased with everything else, and until it comes the mark
  is the site's first letter. The logs hold
  counts only: never the question, a page's text or an address.

## The canvas

A reply may hold a piece of standalone work: a web page, a drawing, a document or a long block of code. The chat
shows a card in its place, and the card opens it in the canvas. Nothing about it is stored and nothing about it is
sent to the model; a piece is read out of the saved text of its reply each time it is wanted.

- **What a piece is** is decided by `CanvasExtractor`, a pure transformer over a reply's Markdown. It reads the
  text once, line by line, and cuts it into `CanvasSegment`s: stretches of ordinary Markdown and `CanvasPiece`s. A
  fenced block is a piece when it is HTML or SVG, by its language tag or by how it begins (`<!doctype html`,
  `<html`, `<svg`), or when it has at least `CanvasExtractor.minimumLineCount` lines, 15, as a `markdown`/`md`
  document or as code. Any other block stays in the Markdown around it, exactly as written, and is drawn by
  `MarkdownSection` as before. A fence still open when the text ends makes a piece that is not yet closed
  (`isClosed`), which is how a reply on its way is read. A block is closed by a bare fence at least as long as
  its own, and a Markdown document counts the fenced blocks inside it in and out.
- **Its kind** is a `CanvasKind`: `html`, `svg`, `markdown` or `code(language:)`. **Its title** is the page's or the
  drawing's own `<title>`, a document's first heading, or else the nearest heading within twelve lines above it;
  with none, the UI names it for its kind ("Page", "Drawing", "Document", "Python code"). **Its identity** is its
  place among the pieces of its reply, which cannot change while the reply streams, with the message's
  identifier: a `CanvasReference`.
- **Versions** are found by `CanvasVersionMatcher`, also pure: a piece anywhere in the chat is a version of the
  open one when it is the same kind (any two pieces of code are) and either has the same title or is the only
  piece in its reply. The canvas remembers the piece it was opened for and, at most, a version stepped back to;
  with none it shows the newest, so a version being written is followed as it arrives.
- **In the chat**, `ReplyBodySection` lays a reply out from its segments, with a `CanvasCard` for each piece. A card
  whose piece is open in a reply still streaming shows that it is being written.
- **The screen** is `CanvasPresenter`, `CanvasViewModel` and `CanvasView`. The presenter is given two closures, the
  open chat's messages and the reply on its way, and builds a `CanvasViewConfiguration` from them whenever the
  view asks, so it holds no copy of anything. The view model holds only what was opened, the version looked at
  and the choice of Preview or Code. A piece still being written is shown as code, and a page is handed to the
  web view only once it is finished.
- **Opening and closing** go through the coordinator (`AppCoordinator+Canvas`): the card calls
  `ChatPresenter.canvasAction`, the coordinator opens the presenter and sets `AppRouter.isCanvasOpen`. A wide screen
  shows the canvas as a trailing column of `RootView`; `CanvasLayout` gives it half of the space beside the chat
  list and puts the chat list away while there is not room for all three, which needs no state of its own, so
  closing brings the list back. A narrow screen shows a sheet (`isCanvasSheetPresented`, which the router keeps in
  step with the width). The canvas closes by its button, by its sheet being swiped away, by the lock, and when its
  piece is no longer in the open chat, as when another chat is opened. Closing sends VoiceOver to the message
  field and raises no keyboard.
- **A generated page is untrusted.** `CanvasWebPolicy` in the domain holds the decisions and `CanvasWebPreview`
  carries them out in a `WKWebView`: the document is loaded with `loadHTMLString` and no base address, into a
  store that keeps nothing; scripts run; a compiled `WKContentRuleList` blocks every `http`, `https`, `ws`, `wss`
  and `ftp` request, and no web view is made until those rules are installed, so if they cannot be compiled the
  page is not shown at all; every navigation to anything but `about:` is cancelled, so a link opens nothing, here
  or in the browser; new windows, the camera, the microphone, the motion sensors and the link menu are refused;
  there are no message handlers; and a script run before the page's own, in every frame
  (`forMainFrameOnly: false`), takes away peer connections, the one way to the network that is not a request. The
  log notes that a navigation was cancelled and never its address.
- **Peer connections in frames.** WebKit runs the start script at the start of a frame's empty first document and
  of the documents frames load, sandboxed `srcdoc` frames included, but not in the empty document a frame holds
  while it waits for a document of its own: a `srcdoc` not yet loaded, an address the rules block, a
  `javascript:` address. A page could take a working `RTCPeerConnection` from such a frame's `contentWindow` at
  once. Measured on the simulator (iOS 27) with a probe page that makes or reaches frames 23 ways, at once and three
  seconds later, plus scripts inside `srcdoc` frames, sandboxed ones among them, that report on themselves: before,
  10 to 12 checks leaked (the frames above, and a frame in a declarative shadow root), and a listener on the Mac
  received STUN binding requests; the web view also published multicast DNS names for its candidates. So
  `CanvasWebPolicy.startScript` now seals frames itself, as the Android app's does: every way a script makes a
  frame or reaches its window (inserting nodes or markup, `document.write` and `open`, `contentWindow` and
  `contentDocument`, shadow roots and the like) seals every frame in the page, walked by index, and installs the
  same script in each; a frame made by the parser is sealed by a `MutationObserver`, and one whose `load` handler
  runs at once by a listener ahead of the page's. Everything it relies on is taken before the page runs. After:
  `LEAKING: 0`, no STUN packet and no multicast DNS name.
- **What fails closed.** The script can only seal a frame it can reach, and the one frame in a page it cannot reach
  is one whose `sandbox` puts it in an origin of its own. So no frame is given a sandbox: the attribute is taken off
  anything before it is put in the page, `setAttribute`, `setAttributeNS`, `toggleAttribute`, `setAttributeNode`,
  `setNamedItem` and the `sandbox` property ignore it, and the list of flags the page is handed changes nothing; a
  frame the sweep still cannot reach, such as one the parser made with a sandbox, is taken out of the page. Markup
  given to `setHTMLUnsafe` or `Document.parseHTMLUnsafe` is read without declarative shadow roots, so a script
  cannot hide a frame in a closed one. Measured: a sandboxed frame in the page's markup or made by `innerHTML` is
  removed before its own script can report; one written into a shadow root by `setHTMLUnsafe` is never made; and
  one sandboxed by `setAttribute`, the property, an attribute node, its list of flags, or after it was put in the
  page is given no sandbox and is sealed.
- **Declarative shadow roots.** The parser makes a shadow root from `<template shadowrootmode>` without any script
  being asked, so the sweep neither sees it made nor looks inside it, and a frame there (in a closed one, a sandboxed
  frame above all) was out of its reach. Three things close that. `CanvasWebPolicy.document(for:text:)` hands the
  web view the page, and a drawing, through `CanvasShadowRootTransformer`, which renames `shadowrootmode`,
  `shadowroot`, `shadowrootdelegatesfocus`, `shadowrootclonable` and `shadowrootserializable`, in any case,
  wherever an attribute's name can begin and end, to `data-hearth-…`: the template stays an inert template. It
  does not read the markup as the parser does, so it also renames the words where one stands alone in the page's
  text; one too many does no harm. The start script makes `document.write` and `writeln` do nothing, since a name split between two writes
  cannot be renamed reliably. And its sweep keeps every open shadow root it comes across, whoever made it, and watches it as it does
  one a script made; since a frame in a shadow root is not among the page's frames by index, a frame the sweep
  finds anywhere, or whose window is asked for, is sealed then and there. Which other ways make such a root was
  measured in a `WKWebView` on the Mac and in Chromium: `document.write` and `open` made one (one split between two
  writes too), as did `setHTMLUnsafe` and `Document.parseHTMLUnsafe`, which were already covered;
  `Range.createContextualFragment`, `DOMParser`, `innerHTML`, `insertAdjacentHTML` and `execCommand("insertHTML")`
  made none. With a probe page making frames in shadow roots those ways and the script put in the page itself
  (not run by the web view in each frame), the script as it was left every one of them working; after, every frame
  was sealed and no write made a root.
- **What is not shut off.** A closed declarative shadow root can still be made by a frame's own document, a `srcdoc`
  whose markup hides the attribute's name behind character references, say; the web view's own start script runs in
  that document, as it does in a sandboxed frame there. The sweep is a script that stands between the page and the
  engine rather than a rule the engine enforces: it covers every way to make or reach a frame the probe tried, but a
  way it does not intercept would reopen it. `<link rel="dns-prefetch">`, `<link rel="preconnect">` (in the markup
  or added by a script) and links caused no lookup and no connection from the canvas, measured by matching the Mac's
  DNS log against lookups of the same names and by a listener on a local port, while the same page in Safari on the
  simulator caused both; no change was needed for them.

## Sync

Sync keeps ordinary chats, projects, memories and scheduled tasks in step between devices through Hearth Hub, a small server of the
user's own in a separate repository. The format on the wire, the conflict rule and what a client must do are
written down in the hub's `docs/WIRE_FORMAT.md`; this section says how this app does it.

- **Layers.** `SyncService` (data) makes the three requests over `URLSession`; the DTOs in `SyncDTOs.swift` are the
  wire's shapes, `JSONValue` keeps raw JSON, `WireTime` reads and writes the wire's times from whole milliseconds,
  and `SyncUnknownFieldsDTO` keeps and gives back fields a newer app wrote. `KeychainService` keeps the access
  token. In the domain, `SyncDataProvider` and `SyncStoreProvider` are the closure witnesses over them;
  `Conversation+DTO`, `Project+DTO` and `Memory+DTO` map each model to its body and back; `SyncPlanner` is the pure
  decision-making; `SyncInteractor` carries one sync out through the stores; and `SyncStore` holds the settings,
  the status and the journal. In the UI, `SyncScheduler` decides when to sync and `SettingsPresenter+Sync` with
  `SyncSection` is the page.
- **Stamps.** Every synced item carries the time it last changed: `Conversation.modifiedAt` (new; separate from
  `updatedAt`, which is when the chat was last active and orders the list, and which a rename or a pin leaves
  alone), `Project.updatedAt` and `Memory.updatedAt`. Only the stores stamp, with `SyncClock.stamp`, which is now or
  a millisecond after the previous stamp if that is later, so a change made here always wins over the copy it
  changed. Items saved before sync are read with their old times as their stamps. A memory also gains `syncID`, a
  UUID, since its `m3` handle is counted afresh on each device and cannot name it between them; it is written back
  to the file the first time it is read.
- **What the stores report.** `ConversationStore`, `ProjectStore` and `MemoryStore` call `onLocalChange` after each
  change made here, `.changed` or `.deleted` with the stamp for its tombstone. A private chat is never reported, and
  neither is erasing (`deleteAll`, `MemoryStore.eraseAll`). `SyncStore.record` keeps each deletion as a tombstone in
  the journal until the hub takes it, and `SyncScheduler.localChangeHappened` syncs three seconds after the last
  change. Changes that arrive from another device go in through `applyRemote`, `deleteRemote` and
  `ConversationStore.releaseRemote(from:)`, which write the item as it came and report nothing.
- **The journal** (`SyncJournal`, a JSON file in a `Sync` folder beside `Conversations`): the opaque install
  identifier, the hub's database identifier and the cursor, the stamp of each item as the hub holds it, the
  tombstones not yet sent, and the unknown fields kept for each item. It is read at once at launch so nothing is
  recorded before it. The hub address and the switch are in the user defaults; the token in the Keychain only.
  A token is only ever sent to the hub it was saved for: `SyncStore.update` forgets it, with the journal, whenever
  the address changes to another hub or to none, so the page shows that none is saved and asks for one again;
  saving a token keeps the address typed with it first.
- **A sync** (`SyncInteractor.sync`) pulls the hub's changes after the cursor, page by page, has the planner weigh
  each against the local copy (later stamp wins; an equal one is the same version), applies what wins and saves the
  cursor after each page; then it sends each local item whose stamp is not the one the hub holds, and each
  tombstone. A 409 means the hub holds a later copy, which is taken unless the item has changed here again. An
  item over the hub's 20 MB is not sent, is counted, and the status line says how many stayed on the device. A
  different hub identifier (another hub, or the same one started afresh) starts again from nothing, which is also
  how a first sync merges: what the hub lacks is sent, what the device lacks arrives, and the later copy wins where
  both have one.
- **Bookmarks** (`Message.bookmarkedAt`) are part of their chat and sync with it, so two devices that each bookmark
  in the same chat before either syncs keep only the later copy's bookmarks, as with any two changes to one chat.
- **Tags** (`Conversation.tags`) are part of their chat too and sync with it in the same way ("Tags" above).
- **The open chat.** `ChatPresenter.isWriting` tells sync that a reply, picture or report is streaming into a chat;
  such a chat is neither replaced nor sent, and the cursor stays before its change so the next sync weighs it again.
  The reply's save at the end is a change like any other and triggers a sync. When another device changes the open
  chat, `conversationsChangedRemotely` shows the new copy, or a new chat if it was deleted.
- **When.** `SyncScheduler` syncs only once the chat has read the stores (`ChatPresenter.onStoresLoaded`, after which
  the coordinator reads the tasks), then each time the app comes to the front, a few seconds after a change, and on
  "Sync now"; one at a time, a request during a sync running one more after it. While the app stays in front it runs
  a quiet pass every 60 seconds, so another device's changes appear without reopening it; the passes stop when the
  app goes to the background (`RootView` tells the coordinator) or sync is turned off, and a pass that falls due
  while another runs is let go rather than queued. Saving a token, turning sync on or changing the address syncs at
  once (`SettingsPresenter+Sync`, through `SyncControls.settingsChanged`, which also starts or stops the passes).
  The waits are `SyncScheduler.Timing`, which the tests replace. A failure only sets `SyncStore.failure` for the
  status line.
- **In the background** (iPhone and iPad), `BackgroundRefresh` asks for a `BGAppRefreshTask` whenever the app goes to
  the background and at the end of each refresh, no sooner than 15 minutes on. Its identifier is the bundle
  identifier with `.sync` after it, listed under `BGTaskSchedulerPermittedIdentifiers` in `project.yml` with the
  `fetch` background mode; `HearthApp` runs it with SwiftUI's `.backgroundTask(.appRefresh)`.
  `AppCoordinator.backgroundRefreshAction` reads the stores if the app has not yet (never asking the chat server for
  its models) and runs one sync through `SyncScheduler.backgroundSync`, which writes the journal before returning.
  The Mac keeps the app running anyway, so on Mac Catalyst none of this is built.
- **Never synced:** private chats, not even as a tombstone; the settings; any address; the profile and its photo;
  the token. The logs hold counts and kinds of failure, never a title, a message, an address or the token.
- **Erasing** stops any sync, turns sync off and forgets the address, the token and the journal
  (`SyncScheduler.stopAndReset`) before anything is deleted, and deletes nothing on the hub.

### Guards added after an audit

- **Each change is weighed as its turn comes.** A page of up to 200 changes is planned at once for its cursor, but
  applying takes time, so `pull` asks `SyncPlanner.decide` again for each item just before carrying it out. A chat
  renamed, or begun to be written to, while earlier items were applied is then kept or put off, not overwritten.
- **The same memory from two devices is kept once.** Devices used apart may each have remembered the same fact
  under its own identifier. `MemoryStore.applyRemote` keeps the one whose identifier sorts first, which every
  device works out alike: the other is passed over when it arrives, or forgotten as a deletion when it is held.
- **An item too large for the hub** is remembered at that version in the journal (`SyncJournal.refused`, read as
  `SyncStore.tooLarge`), so across launches, and not built again until it changes.
- **The journal is written every 25 uploads** and at the end of a sync, not after each item.

## Scheduled tasks

A task is a question the hub puts to a cloud model on a schedule; the hub files each answer as a new chat in the
user's account, which reaches every device through sync. The app only makes, changes and deletes tasks and shows what
they filed. The body is the hub's (`WIRE_FORMAT.md`, section 7; `Spec/wire/task*.json`).

- **The model.** `ScheduledTask` (a `Tagged` UUID, title, prompt, model, `TaskSchedule`, on or off, web search, and
  what the hub writes: `lastRunAt` and `lastRunFailed`). `TaskSchedule` is `.daily(time, timeZone:)`,
  `.weekly(time, weekday:, timeZone:)` with 1 for Monday, or `.once(Date)`; a time is a `TaskTimeOfDay`, `HH:MM` on
  the wire. A schedule is saved in the device's current time zone. `ScheduledTask+DTO` maps it to `TaskBodyDTO`, whose
  `lastRunAt` is written as `null` before the first run; a schedule of a kind this app does not know fails the
  mapping, so the item is passed over like any unreadable body.
- **Cloud only, or Automatic.** The first choice, and the one a new task starts with, is Automatic, written as the
  model `auto` (`ScheduledTask.automaticModelID`): the hub asks Kimi in the cloud, then a model of its own
  if the graphics card is free. After it, `ScheduledTask.cloudModels` keeps the server's models whose name ends in
  `:cloud` or `-cloud`, in any case; the editor says when there are no others, and keeps an existing task's model
  even if the server no longer lists it. The list and the editor show `auto` as "Automatic".
- **Kept and synced** like projects: `TaskStore` through `TaskDataProvider` (a `SavedItemDataProvider`, one file each
  in a `Tasks` folder), stamped with `SyncClock`, reporting `onLocalChange`, with `applyRemote` and `deleteRemote` for
  the hub's changes. Sync kind `task`, pushed after memories. The hub's runner writes back with `updatedBy: "hub"`
  and a later stamp, so its run is taken by the ordinary stamp rule; a change here after it keeps `lastRunAt`, and
  unknown fields are given back as for every kind. Erasing the device lets the local copy go after sync is forgotten;
  the hub keeps running the tasks.
- **Needs sync.** `ScheduledTasksPresenter.isSyncOn`: without it the page explains that tasks run on the hub, leads to
  the sync page through the settings' own navigation, and Add is disabled.
- **From the composer.** "Schedule a task" under the + button asks the coordinator (`chatPresenter(_:didRequestTaskWith:)`)
  for a task asking what is being written; the composer keeps its text. With sync on, `beginTaskAction(prompt:)` fills
  the editor, title left empty, and the router shows it over the chat (`AppRouter.taskSheet`); the presenter's
  delegate closes it on save, cancel or delete. With sync off the router shows the same notice instead, and Set up
  sync opens the settings on the sync page once the notice has gone.
- **On screen.** Settings → Scheduled tasks lists each task with `TaskScheduleFormatter`'s words ("Every day at 7:30",
  "Every Friday at 18:00", "Once, 20 Nov at 9:00"; 12-hour where the language uses it) and its last run ("Ran today
  at 7:30", "Last run failed", "Not run yet"), with a switch; a row, which ends in a chevron, opens the editor (`ScheduledTaskEditorForm`) pushed within the
  settings' own navigation, without a back button since Cancel and Done stand in its bar. Only a task begun from the
  composer shows the editor as a sheet of its own (`ScheduledTaskEditorView`).
- **What they file.** A chat the hub filed carries `taskId`, which schema 1 does not define: it stays among the
  unknown fields (and so in the shared vectors) and is also read into `Conversation.taskID` and written back by
  `Conversation.syncBody()`. The chat header shows "Scheduled task". The chat list gathers these chats under their
  own heading, Scheduled tasks, after Pinned and before Today, newest first (`ConversationGrouper`); they are left
  out of the dated groups, a pinned one stays under Pinned alone, the heading is hidden when there are none, and a
  search finds them as it finds any chat.
- **Announcing an answer.** `SyncInteractor` reports, through `didReceiveTaskResults`, the chats with a `taskID` that
  a pull brought in new to this device, except during a pull from the start (a first sync, or a hub started afresh),
  which would bring in every answer ever filed. `TaskResultNotificationPlanner` posts at most three, only with the
  Scheduled tasks switch on and the app not in front: the chat's title and the first 100 characters of the answer.
  A tap opens the chat as a reply notification does.

## Settings, the profile and erasing

Settings is one sheet with one Presenter; on a Mac it is a window of its own instead (see below). Its first page is a list (`SettingsView` and `SettingsSections`): the
profile row, then Chats (Memory, Suggest follow-up questions, Web search, Search by meaning, Scheduled tasks), Voice & Pictures,
Notifications, Appearance & Privacy (theme, Vibration, the lock), Servers & Sync, and Erase all data on this device
last. Section headings are in Title Case, as written. Most rows lead to a page pushed from the list, drawn as cards
(`SettingsPage`, `SettingsCard`), and say beneath their title how things stand there (`SettingsPresenter+Status`:
"On · 12 saved", "Connected · 14 models", "On · synced 2 min ago"), which VoiceOver reads with the title as one
label ("Memory, On, 12 saved"). Cloud providers, under Servers & Sync, is described in its own section above.

- **Saved as it is made.** There is no Done and no Cancel, only the round close button at the trailing edge, as on
  every sheet that is not an editor. A switch or a choice is kept at once
  (`SettingsPresenter.keepAction`). Typed text, the names, the instructions, a voice's name and the server addresses,
  is kept when its field is left or submitted (`keepOnLeaving`), when its page closes, when the app leaves the front,
  and when the sheet goes, by its close button or by a swipe (`RootView` reports the dismissal). Nothing is written per
  letter and nothing typed is lost.
- **A window of its own on a Mac.** The Mac build may open more than one window
  (`INFOPLIST_KEY_UIApplicationSceneManifest_Generation`, for the Mac only), and `HearthApp` declares a second
  `WindowGroup` with the id `SettingsWindow.id`. The router still says whether the settings are showing
  (`isSettingsPresented`); where `usesSettingsWindow`, `SettingsPresentation` opens the window with `openWindow`
  instead of a sheet, and `SettingsWindowRoot` shows the same presenters in it, closes it when the router says the
  settings have gone (the lock, a tapped notification) and tells the router when the window is closed by its own
  button. Asking for the settings again brings the open window forward. The window has no close button of its own,
  hides its contents while the app is locked or hidden, and closes if it is brought back by the system while locked.
  The lock covers every window the app has.
- **Pages are opened by path.** A row appends a `SettingsPageKind` to `SettingsViewModel.path` with a plain button
  (`SettingsLinkRow`). A `NavigationLink` was pushed again on the Mac whenever its row changed, and the profile row
  changes with each letter of the name typed on the page it opens. Keeping the path in the view model also lets the
  coordinator open the settings straight on the sync page.
- **Servers are asked once an address is typed.** `serverAddressesEditedAction` compares the addresses with those
  last acted on: a new chat server makes the coordinator fetch the models, a new speech server lists its voices, a
  new picture server says what it can do. Test connection sits under the four fields and keeps them first.
- **Kept their own way**: the lock, which is only turned on once the owner has unlocked (`lockAction`); the
  notification switches, which may ask the system for permission; and the sync page, kept in `SyncStore`. Their
  values are carried over as saved when anything else is kept, so another change cannot turn them on early.
- **The lock's words.** `AuthenticationProvider.biometry` reports a `BiometryKind` from `LAContext.biometryType`, and
  `UnlockWording` names the switch, the lock screen's button and the reasons shown by the system from it: "Require
  Face ID or passcode", "Require Touch ID or password" on a Mac, "Require passcode" without biometrics.
- **VoiceOver** is told the outcome of the connection test and of the hub check (`Dependencies.announce`). A memory
  can be deleted by swiping it, from its menu, with Edit, or by the VoiceOver action.
- **The access key** is what the sync page calls the hub's token. Code and storage still say token, so a key saved
  by an earlier version is found.
- **The profile.** The full name and the nickname are fields of `ServerSettings` (`UserProfile` gives the
  initials and the name to call the user by). The nickname took the place of the earlier `userName`, whose saved
  key is still read. The greeting prefers the nickname, then the first word of the full name, then a name found
  among the memories; `PromptBuilder` tells the model the name in one line, in private chats too, since it is a
  setting and not a memory. The photo is cut to a small square JPEG and kept by `ProfileStore` in a `Profile`
  folder beside `Conversations`.
- **Erasing.** The last row of the list erases what the device holds, behind a confirmation. Sync is stopped,
  turned off and forgotten first, so nothing erased here is deleted from the hub or another device.
  `EraseInteractor` asks each store in turn (`MeaningSearchStore.erase`, which removes both indexes,
  `ConversationStore.deleteAll`, `ProjectStore.deleteAll`, which removes the texts of every reference file too,
  `MemoryStore.eraseAll`, `ProfileStore.removePhoto`) and last `SettingsStore.reset`, which removes the saved
  settings and goes back to the build-time defaults, as on first launch. The chat is quietened first so that
  nothing is written meanwhile, and a failure part of the way leaves the settings in place to try again. The screen
  is then refilled from what is saved, so that closing the sheet does not write the erased settings back.

## The welcome tour

A new install opens on a tour of six pages (`Screens/Tour`), then on the empty chat, which asks for a server as before.

- **When.** Once the saved chats are read, `TourRules` (domain) weighs the note in `TourStore` against them: no note
  and no chats is a new install and is shown the tour; chats without a note mean the app was in use before the tour
  existed, and the note is written silently. `TourPresenter` holds a tour that is owed while the app is locked or a
  sheet is over the chat, and offers it again on unlock and when the app comes forward.
- **Leaving** by Skip, Get started or a swipe writes the note. It is kept in the user defaults apart from the
  settings, so erasing everything on the device does not bring the tour back.
- **Again.** Take the tour, under the profile row of the settings, opens the same tour over the settings
  (`AppRouter.isSettingsTourPresented`); the first one shows over the chat (`isTourPresented`).
- **The wording** is all in `Strings+Tour.swift`, put into pages by `TourPages.all(for:)`, which words a few points
  for the device: a Mac's persona chooser and dictation, and the watch on a phone only.
- **Launch arguments**, debug builds only: `-HearthShowTour YES` shows the tour at that launch whatever is saved,
  `-HearthShowTour NO` keeps it away, and `-HearthScreenshots YES` keeps it away too.

## Hold to talk

Pressing and holding the resting composer dictates through the same flow as the microphone button
(`ChatPresenter+Voice`). `HoldToTalk` is the pure state of one press (idle, starting, recording), kept on
`ChatViewModel`; a release is recorded before anything is awaited and checked again after each step of starting,
so a finger lifted early can never leave the recorder running. The words are held until the press ends, then put
in the draft with the composer focused; nothing is sent. `DictationService` measures the level of the audio it
already taps (`VoiceLevelMeter`) and `DictationProvider.levels` carries it to the dots in `HoldToTalkRow`.

## Voice with the camera

A voice conversation may have the camera on. While it is, each spoken turn is sent with one still picture taken as
the words end. No video is recorded or sent.

- **The provider.** `CameraProvider` in the domain is a struct of closures: ask for leave, start facing one way,
  stop, flip, take one frame, say what cameras there are, and hand over the layer the live picture is drawn in.
  `CameraProvider.live()` is backed by `CameraService` in the data layer, an `AVCaptureSession` with a video output
  whose pictures are let go unseen unless a frame has been asked for; the one asked for is encoded as JPEG. All of
  it runs on the service's own queue. The preview is a plain `CALayer` as far as the domain and the UI know;
  `CameraPreviewSurface` holds it in a view.
- **The account.** `VoiceCamera` is the pure state, kept on `VoiceViewModel`: off, asking, starting or on, which
  way it faces, and why it is off if the user would expect otherwise. Every attempt to turn the camera on is
  numbered, and each step of it is checked against that number, so an attempt overtaken by the screen closing, the
  app leaving the front or another tap can never leave the camera running. `VoiceCamera.control` says whether the
  button is hidden (no camera), disabled (the chosen model cannot see; the screen says so, and no other model is
  chosen for the user) or enabled.
- **The presenter.** `VoicePresenter+Camera` asks for leave only when the button is first turned on. A refusal
  leaves the conversation as it was and shows a `PermissionNotice` that leads to the system's settings. The camera
  is stopped by its button, by the conversation ending, by the screen going away for any reason, and by the app
  leaving the foreground (`VoiceView` watches the scene phase); it starts off every time the screen opens. The
  system's own question about the camera also takes the app from the front, so an attempt that is only asking is
  left to finish unless the app goes off screen altogether.
- **The picture.** When the listener hears the end of a turn, the loop asks for one frame before anything is sent.
  The frame goes through `PhotoLoader.downscaledJPEG`, the same shrinking an attached photo is given, and is handed
  to the chat with the words (`ChatPresenter.submit(text:imagesJPEG:style:onDelta:)`), where it is an ordinary
  `Message.imagesJPEG`: shown on the user's message, saved with the chat, sent to the model, and closing memory, in a
  private chat as in any other. A frame that cannot be taken or read means the turn goes without one.
- **In the simulator** there is no camera. A debug build for the simulator uses `CameraProvider.simulated()`, which
  serves a drawn test card for each side (`SimulatedCameraService`). Launching it with the argument
  `-HearthVoiceScript "words"` also puts a scripted listener in place of the recogniser, which hears those words
  once, twenty seconds after listening begins, and a voice that says nothing and asks no speech server; with empty
  words it hears nothing. All of it is inside `#if DEBUG && targetEnvironment(simulator)` and is in no build that ships.
- **Pictures for the README.** Launched in the simulator with `-HearthScreenshots YES`, a debug build takes its data
  from stand-ins instead (`AppSources.screenshots()`, `SimulatorStandIns+Screenshots.swift`, `ScreenshotSamples`):
  placeholder server addresses such as `https://my-server:11434`, a chat server that lists `gemma4` and two cloud
  models and answers with one fixed line, a hub that keeps what it is sent, a key for the cloud plan that counts as
  saved with a sample of its usage (`CloudUsageProvider.screenshots`; the cloud service is not asked), and stores that start, when empty, with
  the sample chats, project, memories and scheduled tasks of a made-up Sam. Install the app afresh before using it,
  and pass the argument on every launch. It is behind the same `#if` and in no build that ships.

## The watch

The watch app (`Watch/`) is a voice conversation and a list of recent chats. It cannot do the two things a
conversation needs: watchOS has no speech recogniser, and the user's servers are reached over a private network that
only the phone is on. So the phone lends it both, over WatchConnectivity, and the iPhone has to be within reach.

```
Watch                                         iPhone
WatchRecorder: records until a pause   ──▶    WatchRelay: RecordingTranscriptionService turns the sound into words,
WatchSpeaker: plays each sentence      ◀──    ChatPresenter.submit(style: .voice) asks the model, SpeechInteractor
                                              voices each sentence as it is written
```

- **What they say to each other** is `HearthWatchLink`, a target of the package with no dependencies, which is all
  the watch app is built from: `WatchRequest` (status, start or resume a session, say, stop, choose a model) and
  `WatchEvent` (status, heard, sentence, clip, finished, failed), carried as binary property lists so that sound is
  not swollen into text. The status lists each model by a name no other has and by its identifier, and a model is
  chosen by the identifier; a side whose app is older reads and sends the name alone. A sentence's sound that is too long for one message goes as several `clip`s in order.
- **When to stop recording** is decided by `SpeechPauseDetector` from the microphone's loudness: the room is
  measured for the first moments, a voice is whatever rises well above it, and 1.4 seconds of quiet after a voice
  ends the recording, as on the phone. A recording is capped so that it fits in one message.
- **The conversation is the chat screen's own.** `WatchRelay` has no chat of its own: it drives `ChatPresenter`
  through closures (`AppCoordinator+Watch`), so what is said on the wrist is there to read on the phone, is named,
  remembered and synced like any other chat, and uses the model chosen there. Starting a session on the watch
  therefore changes which chat the phone shows.
- **The voice** is the phone's: each sentence is synthesised by the speech server and sent as MP3. Without a speech
  server, or if it fails, the sentence goes as text and the watch speaks it in a system voice, which its settings
  then offer to choose.
- **Woken in the background**, the app builds its coordinator in `HearthApp.init`, so that the relay exists before
  any window does; the relay reads the saved chats and the models itself, and holds background time for each turn.
- **The lock** does not cover the watch: a watch on the wrist is unlocked by its own passcode, so it may list and
  carry on chats while the phone's copy of Hearth is locked.
- **In a simulator**, `-HearthWatchSample home|voice|settings` runs the watch app against stand-ins (debug builds
  only), which is how its screenshots are made. Two paired simulators do not reliably see each other's app, so the
  link itself is tried on real devices.

## Notifications

Local only (`UserNotifications`); nothing goes through a server. `NotificationService` in the data layer posts
them and reports taps, and the domain reaches it through `NotificationProvider`, a struct of closures.

- **When.** As a reply or a picture finishes, `ChatPresenter.notifyReplyFinished` asks `ReplyNotificationPlanner`,
  which says nothing unless the Replies switch is on and the app is not in front of the user at that moment
  (`AppRouter.isSceneActive`, kept current by `RootView`). A turn that failed or came to nothing is not announced.
- **What.** The chat's title and the start of the reply, or "Your picture is ready". A private chat's
  notification carries neither its title nor its words.
- **Permission** is asked for the first time the switch is turned on. If the system refuses, the switch stays
  on and the page says where to allow it.
- **A tap** opens the chat: the coordinator listens to `NotificationProvider.taps` for as long as the app runs.
- **Scheduled tasks** have their own switch, for answers the hub filed that sync brings in (see "Scheduled tasks").
- **A new kind of notification** gets a switch only once it does something. Its row goes in the card on
  `NotificationsPage`, where a comment marks the place.

## Kept in step with Android

The Android app is a separate code base that must behave like this one. What the two have to agree on is written
down as data in `Spec/` (its `README.md` says how it is laid out and how to add to it), and each side's tests read
it: here `HearthDomainTests` (`Spec*Tests.swift`) and `HearthDataTests` (`SpecWireTests.swift`), straight from the
folder by `#filePath`, with no copy; on Android a copy kept by its `tools/sync-spec.sh`. Hearth Hub round-trips the
wire examples. So far the vectors cover pure functions only, and they settle these:

- **The date** in the system message and in every research prompt is `PromptBuilder.dateText(for:timeZone:)`:
  English, weekday day month year with no commas (`Monday 16 November 2026`), whatever the device's language, in
  the device's time zone. Both builders take a `timeZone`, the device's by default, so the tests can fix it.
- **The tools** are explained in the system message memory first, then search.
- **The search query** (`PromptBuilder.searchQuery`) is the latest user message on one line, blank lines left out,
  joined by single spaces, cut to `maximumSearchQueryLength` (200); white space alone is no query.
- **A memory** is refused as already saved when one is the same whatever its case or accents.
- **Titles.** A provisional title is the first `Conversation.provisionalTitleLength` (48) characters; a title typed
  by hand, in the chat list or the chat's menu, goes through `Conversation.renamedTitle(from:)`, trimmed and cut to
  `maximumRenamedTitleLength` (80); a title a model wrote goes through `Conversation.generatedTitle(from:)`, its first
  line that is not blank, unwrapped, cut to 60.
- **Tags** follow `TagRule` ("Tags" above), and `Spec/vectors/tag_rule.json` holds both apps to it
  (`SpecTagRuleTests` here): the separators, what is taken out, NFC, the white space, the `#`, the cut at 24
  scalars by whole characters, the key (each scalar's simple lowercase, U+0130 left as it is, then NFC), eight
  to a chat, the spelling shown and the order of the tags in use, both compared scalar by scalar. Android must
  not use `String.lowercase()`, `Character.toLowerCase` for U+0130, `String.compareTo` or a collator for any of
  it. The optional `tags` array is in `Spec/wire/conversation.json`.
- **The tags sheet, list and search: the behaviour both apps keep** ("Tags" above). The field is cut in the same
  turn as the change to it and only the save waits; closing adds what was typed and not entered; the sheet's rows
  are settled as it opens and none moves or goes until it closes; it closes when its chat has gone. The list
  filters its tags by key. A search shows a message it found before a tag, and is told the tag being looked at
  without the chats being read again. Writes of one chat reach the disk in the order asked for.
- **Reference files: the safeguards both apps keep** ("Projects" and "Document passages and citations" above;
  Android's are in its `ProjectStore`, `ProjectStoreFiles`, `SyncStore`, `SyncJournal` and `ProjectDataProvider`).
  A launch at which a project's texts could not be moved lists the projects that were read and syncs nothing; a
  text that is not as long as its record says is never the file's text (here its fingerprint is asked too, since
  Swift's count of characters can change with the system); the store's changes are made one at a time; the
  version a hub refused is kept in the journal as the optional `refused`, beside `keptHere`, and forgotten with
  the hub; the passage sheet tells a file that has gone from a passage not found in it; and Windows-1252 is read
  by one table on both, the five empty bytes as the controls of their own numbers.
- **A chat shared as a web page** is `ConversationHTMLExporter`'s page, and the PDF is that page printed. It is not
  yet in `Spec/`: the structure, the escaping (`&`, `<`, `>`, `"`, `'` everywhere; links only to `http` and `https`;
  nothing a message holds passed through as markup), the 15 MB of pictures a page holds and the file's name
  (`ExportFileName`) are settled by `ConversationHTMLExporterTests`.
- **A cloud provider's model** is identified as `provider::name`, the provider being `openai`, `gemini`, `openrouter`,
  `anthropic` or `custom` (`ModelAddress`); it travels in the same `modelId` string as a server's model, so the wire
  examples are unchanged. Keys never leave the device they were typed on.
- **Cloud providers: the rules both apps keep.** They are not yet in `Spec/`; "Cloud providers" above gives each in
  full, and the tests named there settle them here.
  - *Falling back.* A model that is wanted and not listed gives way only to a model on the user's own server,
    never to a cloud provider's; with no server model, no model is chosen. A provider's model is chosen unasked
    only when no chat server is set and no model was ever chosen (`ModelFallbackRule`).
  - *Side requests* go to the server when one is set: a model the server runs itself first (the default if it is
    one), a `:cloud` model only when it runs none, and not at all when it lists none (`SideRequestRule`).
  - *Summaries.* The length at which a chat is summarised comes from the chat's model; the side-request model
    only writes the summary, and one request carries at most half of what the smaller of the two models takes.
  - *Plain HTTP* for the custom provider: private, loopback, link-local and carrier-grade addresses, names of one
    word, `.local` and `.ts.net`, and nothing else (not `.lan`, `.internal`, `.home.arpa` or `.localhost`).
    Numeric hosts are judged as `inet_aton` reads them, IPv4 carried in IPv6 as IPv4, and a URL with a user name
    or password is refused. Android's network security configuration must allow the same and no more.
  - *Keys.* Printable ASCII only; the last four characters shown only of twenty or more. A first launch after
    install forgets every cloud key found. The custom provider's key is forgotten when its scheme, host or port
    changes and when the provider is set up where there was none; its name, address and key are saved together or
    not at all. A key that is saved and cannot be read is an error (`keyUnreadable`): nothing is sent without it,
    and the keys are read again when the app comes to the front.
  - *Streams.* Lines end at `\n` only (a `\r` before it dropped); a line past 1,000,000 bytes is an error; a
    successful answer with no `data:` line is an error, not an empty reply.
  - *Models.* No "Sees pictures" for a model whose list says nothing of it, though pictures may be sent; such a
    model with `embed` in its name is not listed. OpenRouter's `reasoning.mandatory: true` means no `reasoning`
    field when thinking is Off. Models that share a short name are shown with their source, or by their whole
    name within one source.
  - *The footer* of the cloud providers page (`cloudProviders.footer`) and the two new strings
    (`cloudFailure.keyUnreadable`, `cloudProviders.keyUnreadable`) are to be worded alike.
- **Limits count characters as each platform sees them.** Swift counts whole characters, so an emoji with a skin
  tone or a letter with a combining accent is one; Android counts UTF-16 units and cuts only where a character
  begins. The same long text may be cut at a different place on each; no attempt is made to make the counts agree.
- **The canvas start script** differs on purpose in three places, each a Chromium matter (see the comment on
  `CanvasWebPolicy.startScript`): Android has `sendBeacon` answer that nothing was sent, where here the content rules
  block a beacon like any other load; Android replaces `Document.parseHTMLUnsafe` only where the engine has it, where
  here it is put in place always, the stricter choice; and Android keeps a `DOMParser` from being asked to
  `includeShadowRoots`, an option WebKit's parser does not have.

## Keyboard, confirmations and drafts

- **Commands.** `HearthCommands` (in `AppCoordinator+Commands.swift`), added to the scene in `HearthApp`, puts these in
  the Mac's menu bar and in the list an iPad shows while Command is held: New Chat ⌘N (File), Settings… ⌘, (the app
  menu), Search Chats ⌘F (Edit, in place of the system's Find, which looks in text views the app does not have), Delete
  Chat… ⌘⌫ (Edit) and Show or Hide Chat List ⌃⌘S (View). Each calls the coordinator, which uses the same presenter
  action as the matching button; none acts while the app is locked or a sheet is over the chat. On a Mac Settings…
  opens the settings window, or brings it forward, and leaves the chat's commands free while it is open. Delete goes through
  the same confirmation as the chat's menu. Search Chats shows the chat list first if it is put away.
- **Return in the composer.** With a hardware keyboard Return sends and Shift-Return starts a new line
  (`ComposerReturnKey`, through `.onKeyPress`); the on-screen keyboard sends no key presses, so on it Return still
  starts a new line. Return never stops a reply on its way.
- **Deleting a chat** from its menu, from the chat list or from the keyboard asks first (`ChatViewModel.isConfirmingDeleteChat`,
  `SidebarViewModel.deletingID`). With sync on, and the chat not private, the question says it goes from every device.
- **Unsaved edits.** The project and task editors compare their draft with what they opened with (`ProjectDraft`,
  `TaskDraft`); while it differs the sheet cannot be swiped away and Cancel asks "Discard your changes?".
- **Drafts belong to their chat.** What is being written, with its attachments, is put aside when another chat is
  opened and given back when the first is opened again (`ChatPresenter+Drafts`). It is held only while the app runs;
  a sent message being edited is not kept as a draft.

## Conventions

- **Actions are named for intent**: `sendAction`, `saveAction`, never `didTapSendButton`.
- **`Kind`, not `Type`**, for enums of cases: `VoiceStateKind`, `AppearanceKind`.
- **Identifiers are `Tagged`**, so a conversation's identifier cannot be passed where a message's is wanted.
- **Protocol conformances go in extensions**: `extension AppCoordinator: ChatPresenterDelegate`.
- **Switches over our own enums list every case**, with no `default`, so a new case fails to compile until it is handled.
- **Concurrency is async/await throughout**, with strict checking on. Presenters, ViewModels and Stores are
  `@MainActor`; everything in the domain and data layers that crosses a boundary is `Sendable`.
- **Logging is `os.Logger`** through `Logger(for: Self.self)`, never `print`, and never anything personal.
- **Haptics go through `Haptics`** (see [DESIGN_SYSTEM.md](DESIGN_SYSTEM.md)), from views only, so that the one
  switch in Settings silences them all. `.sensoryFeedback` and the UIKit generators are not used anywhere else.
- **Every user-facing string** is a constant in `Strings.swift` or one of its `Strings+Topic.swift` extensions. After changing one, run
  `python3 Tools/sync_strings.py`, which rebuilds `Localizable.xcstrings`; CI fails if the two differ.
- **Every interactive control has an accessibility label**, and decorative images are hidden from VoiceOver.
- **Views do not use `if`/`else` to swap content that should keep its state**; they keep both in the tree and
  change `opacity`, hiding the unseen one from touches and from VoiceOver.
- **Comments say why, or what something is for**, in plain English. `///` on every type and on any function
  that is not obvious from its name; `// MARK:` to divide a long file.
- **SwiftLint passes with no warnings** (`swiftlint lint --strict`): lines up to 160 characters, files up to
  400 lines (500 is an error even without `--strict`), function bodies up to 50, type bodies up to 250, and at
  most five parameters. A long file is split by what its parts are for, as `Thing+Part.swift`.
- **Rules of this guide that SwiftLint checks** (`.swiftlint.yml`): no `Binding(get:set:)`, no
  `ObservableObject` family, Combine or `@autoclosure`; `HearthUI` does not import `HearthData`, and nothing
  beneath it imports SwiftUI, UIKit or AppKit; screens and components reach for no singleton
  (`UserDefaults.standard`, `UIPasteboard.general` and the like are handed in); presenters, view models and
  coordinators take the time and new identifiers from an injected closure rather than `Date()` or `UUID()`;
  one binding to a line, with a tuple pattern only for what one call returns; and no `default:` in a switch.
  A switch over text, a number, any `Error` or a type that is not ours keeps its `default:` under a
  `// swiftlint:disable:next no_default_case - why` line that says which it is.

## Adding a screen

1. **Domain first.** Add the models, and an Interactor or DataProvider if the screen needs new work
   done. A provider is a struct of `@Sendable` closures with a `.live()` version. If the state will be
   shared with another screen, add or extend a Store.
2. **ViewModel.** `Screens/Thing/ThingViewModel.swift`: an `@MainActor @Observable final class` of plain
   state, together with any `...Kind` enums that describe it.
3. **Presenter.** `Screens/Thing/ThingPresenter.swift`: a `@MainActor final class` that owns the
   ViewModel and takes its dependencies in `init`. Declare `ThingPresenterDelegate` above it for
   anything that leads off the screen, and hold the delegate weakly. Catch errors here.
4. **View.** `Screens/Thing/ThingView.swift` takes the Presenter. Build it from the design system
   (see [DESIGN_SYSTEM.md](DESIGN_SYSTEM.md)), put its strings in `Strings.swift`, and start loading
   with `.task { await presenter.loadAction() }`.
5. **Coordinator.** Build the Presenter in `AppCoordinator.init`, set `delegate = self`, conform to the
   delegate in an extension, and add a flag to `AppRouter` that `RootView` presents the screen from.
6. **Tests.** Swift Testing, with a `makeTestSubject()` helper and closures in place of the providers.
   Test the Presenter's decisions and any pure logic; do not test SwiftUI itself.
7. **Check.** `swiftlint lint --strict`, `python3 Tools/sync_strings.py`, then the tests and the Mac
   Catalyst build, as in the README.

Files added under `HearthKit` are picked up by the package on their own. Files added or moved under
`App/` need `xcodegen generate`.
