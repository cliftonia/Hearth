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
| **Store** | An `@Observable`, `@MainActor` class of state shared by more than one screen, with `private(set)` properties and methods that change them. | `SettingsStore`, `ConversationStore`, `ProjectStore`, `MemoryStore`, `TaskStore`, `ProfileStore`, `ModelStore`, `CloudUsageStore` |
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
    Chat/                       ChatView, ChatPresenter (+Replying, +Pictures, +Research, +Editing, +FollowUps, +Menu, +Greeting,
                                +Notifications, +Sync, +Usage, +Voice, +Canvas), ChatViewModel
      Components/               The header, a message, the composer and the other sections of the chat, and the cloud
                                plan's usage: UsageRingButton, UsageSheet, UsageWording
      Attachments/              The camera, and loading photos and files
    Sidebar/                    SidebarView (+Projects, +Menu, +Search, +Folds), SidebarPresenter (+Projects), SidebarViewModel, SidebarFolds, its configurations, ConversationGrouper
    Project/                    ProjectView, ProjectPresenter, ProjectViewModel: the sheet that makes or edits a project
    ProjectPicker/              ProjectPickerView, ProjectPickerPresenter, ProjectPickerViewModel: the sheet that files a chat
    Settings/                   SettingsView (the list), SettingsSections, SettingsPresenter (+Servers, +Status, +Profile,
                                +Notifications, +Sync, +CloudUsage), SettingsViewModel, SettingsPageKind (the pushed pages and the rows that
                                open them), SettingsCard, and the pages: ProfileSection, MemoryPage, WebSearchPage, VoicePage,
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
                                the system to wake the app for a sync), and SharedInbox (what the share extension left in
                                the app group)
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

- **Saved** by `ProjectStore` through `ProjectDataProvider`, one JSON file each in a `Projects` folder beside
  `Conversations`. A failed write is rolled back and rethrown, as in `ConversationStore`.
- **Where a chat belongs is the conversation store's to decide** once the chat has been saved
  (`ConversationStore.setProject`), exactly as its pin is, so a copy held open in the chat cannot undo a move
  made from the list. A chat not yet saved carries its project in the open copy until its first save.
  `Conversation.updating(project:)` takes a `ProjectMembership` (`.project(id)` or `.noProject`), because a `nil`
  argument there already means "keep".
- **Deleting a project keeps its chats.** `ProjectInteractor.delete` first takes every chat out of the project
  and only then deletes it, so no chat is left pointing at a project that is gone.
- **In the prompt**, `PromptBuilder` (`PromptBuilder+Project`) adds the project's name and instructions to the
  system message after the user's own standing instructions, then its files, each quoted between markers made
  up afresh for the turn and described as material, never instructions. The files share one allowance of
  60,000 characters. Files that fit it are given whole. Longer ones are searched: `PassageFinder` cuts them into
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

## The chat's bars

The header floats over the head of the conversation and the composer, under any error, over its foot
(`.floatingTopBar`, `.floatingBottomBar`), so replies scroll on beneath both and stop clear of them only at their
ends. iOS 26 softens what passes beneath with the system's scroll edge; earlier systems fade it into the paper. A
chat opens at its latest reply, and when the keyboard rises or the composer grows a line the end of the conversation
rises with it. On a Mac a new chat's composer rests in the middle of the window, lifted there by padding beneath it.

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
- **An item too large for the hub** is remembered at that version (`SyncStore.tooLarge`, for as long as the app
  runs) and not built again until it changes.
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
profile row, then Chats (Memory, Suggest follow-up questions, Web search, Scheduled tasks), Voice & Pictures,
Notifications, Appearance & Privacy (theme, Vibration, the lock), Servers & Sync, and Erase all data on this device
last. Section headings are in Title Case, as written. Most rows lead to a page pushed from the list, drawn as cards
(`SettingsPage`, `SettingsCard`), and say beneath their title how things stand there (`SettingsPresenter+Status`:
"On · 12 saved", "Connected · 14 models", "On · synced 2 min ago"), which VoiceOver reads with the title as one
label ("Memory, On, 12 saved"). A Cloud providers row will go under Servers & Sync.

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
  `EraseInteractor` asks each store in turn (`ConversationStore.deleteAll`, `ProjectStore.deleteAll`,
  `MemoryStore.eraseAll`, `ProfileStore.removePhoto`) and last `SettingsStore.reset`, which removes the saved
  settings and goes back to the build-time defaults, as on first launch. The chat is quietened first so that
  nothing is written meanwhile, and a failure part of the way leaves the settings in place to try again. The screen
  is then refilled from what is saved, so that closing the sheet does not write the erased settings back.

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
  not swollen into text. A sentence's sound that is too long for one message goes as several `clip`s in order.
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
  400 lines, function bodies up to 50, type bodies up to 250, and at most five parameters.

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
