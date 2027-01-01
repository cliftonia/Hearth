import HearthDomain
import PhotosUI
import SwiftUI
import UniformTypeIdentifiers

/// What the plus button offers.
enum AttachmentChoiceKind: Identifiable, Hashable {
    case file
    case camera
    case photoLibrary
    case research
    case pictureMode
    case readAloud
    case scheduleTask
    case newProject

    var id: Self { self }

    var title: String {
        switch self {
        case .file:
            Strings.chooseFile
        case .camera:
            Strings.takePhoto
        case .photoLibrary:
            Strings.photoLibrary
        case .research:
            Strings.researchSwitch
        case .pictureMode:
            Strings.pictureMode
        case .readAloud:
            Strings.readRepliesAloud
        case .scheduleTask:
            Strings.scheduleTask
        case .newProject:
            Strings.newProject
        }
    }

    var systemImage: String {
        switch self {
        case .file:
            "doc"
        case .camera:
            "camera"
        case .photoLibrary:
            "photo.on.rectangle"
        case .research:
            "text.magnifyingglass"
        case .pictureMode:
            "paintbrush"
        case .readAloud:
            "speaker.wave.2"
        case .scheduleTask:
            "calendar.badge.clock"
        case .newProject:
            "folder.badge.plus"
        }
    }
}

/// The plus button: photos from the library or the camera for models that can see, files for any model,
/// the switches that have the next message researched and have replies read aloud, picture mode, a scheduled task asking
/// what is being written, a new project, and, before a chat begins, the persona it is given.
///
/// It opens a menu of the app's own, hung from the button.
struct AttachmentMenu: View {
    let presenter: ChatPresenter

    @State private var isPhotoPickerPresented = false
    @State private var isCameraPresented = false
    @State private var isFileImporterPresented = false

    var body: some View {
        opener
            .fixedSize()
            .accessibilityLabel(Strings.addMenu)
            .largeContentLabel(Strings.addMenu, systemImage: "plus")
            .photoAttaching(isPresented: $isPhotoPickerPresented, presenter: presenter)
            .fullScreenCover(isPresented: $isCameraPresented) {
                CameraPicker { imageData in
                    presenter.addImagesAction([imageData])
                }
                .ignoresSafeArea()
            }
            .documentImporter(isPresented: $isFileImporterPresented) { result in
                presenter.addDocumentsAction(result.documents, unreadableCount: result.refusals.count)
            }
    }

    // MARK: What is offered

    /// A photo can be shown to a model that sees, or handed to the picture server to change or enlarge.
    private var canSee: Bool {
        presenter.viewModel.selectedModel?.canSee == true || presenter.viewModel.isPictureMode
    }

    /// What is added to the message, and the project it may belong to.
    private var additions: [AttachmentChoiceKind] {
        (CameraPicker.isAvailable ? [.camera] : []) + [.photoLibrary, .file, .newProject]
    }

    /// A picture to make: choosing it leaves the composer ready for what the picture should show, and a photo to
    /// change is added from the composer itself.
    private var makers: [AttachmentChoiceKind] {
        presenter.isPictureAvailable ? [.pictureMode] : []
    }

    /// What is wanted less often, kept a row away so that the menu stands clear of the keyboard: a task to schedule,
    /// and the switches for what the next message asks for and how replies are given.
    private var rarer: [AttachmentChoiceKind] {
        [.scheduleTask] + (presenter.isSearchAvailable ? [.research] : []) + (presenter.isSpeechAvailable ? [.readAloud] : [])
    }

    private func isEnabled(_ choice: AttachmentChoiceKind) -> Bool {
        switch choice {
        case .camera, .photoLibrary:
            canSee
        case .file, .research, .pictureMode, .readAloud, .scheduleTask, .newProject:
            true
        }
    }

    private func isOn(_ choice: AttachmentChoiceKind) -> Bool {
        switch choice {
        case .research:
            presenter.isResearchChosen
        case .pictureMode:
            presenter.viewModel.isPictureMode
        case .readAloud:
            presenter.isAutoReadEnabled
        case .file, .camera, .photoLibrary, .scheduleTask, .newProject:
            false
        }
    }

    private func perform(_ choice: AttachmentChoiceKind) {
        switch choice {
        case .file:
            isFileImporterPresented = true
        case .camera:
            isCameraPresented = true
        case .photoLibrary:
            isPhotoPickerPresented = true
        case .research:
            presenter.toggleResearchAction()
        case .pictureMode:
            presenter.togglePictureModeAction()
        case .readAloud:
            Task { await presenter.toggleAutoReadAction() }
        case .scheduleTask:
            presenter.scheduleTaskAction()
        case .newProject:
            presenter.newProjectAction()
        }
    }

    // MARK: The button

    private var plus: some View {
        // The label carries the button's name and keeps to its size, so VoiceOver finds one element the size of the
        // button and nothing beside it.
        Label(Strings.addMenu, systemImage: "plus")
            .labelStyle(.iconOnly)
            .font(.hearth(.subheadline).weight(.semibold))
            .iconGlyphSize()
            // In the text's own colour on a soft fill, so it stands clear of whatever shows through the composer.
            .foregroundStyle(HearthColor.ink)
            .frame(size: HearthSize.composerControl)
            .glassControlSurface()
            .minimumHitTarget()
            .hoverHighlight(Capsule())
    }

    private var opener: some View {
        let viewModel = presenter.viewModel
        return Button(action: { viewModel.toggleDropdown(.attachments) }, label: { plus })
            .buttonStyle(.plain)
            // What can be added, then what can be made, then a row leading to the rest, each with its symbol.
            .dropdown(isOpen: viewModel.openDropdown == .attachments) {
                AttachmentDropdown(presenter: presenter, additions: additions, makers: makers, rarer: rarer) { menuRow($0) }
            }
    }

    private func menuRow(_ choice: AttachmentChoiceKind) -> some View {
        DropdownRow(title: choice.title, systemImage: choice.systemImage, mark: isOn(choice) ? .tick : .none) {
            presenter.viewModel.openDropdown = nil
            perform(choice)
        }
        .disabled(!isEnabled(choice))
    }
}

/// The plus button's menu: what is wanted most, a row that leads to the personas while one can be chosen, and a row
/// that leads to the rest.
private struct AttachmentDropdown<Row: View>: View {
    /// The lists the menu can show, one at a time.
    private enum PageKind {
        case main
        case personas
        case more
    }

    let presenter: ChatPresenter
    let additions: [AttachmentChoiceKind]
    let makers: [AttachmentChoiceKind]
    let rarer: [AttachmentChoiceKind]
    let row: (AttachmentChoiceKind) -> Row

    @State private var page: PageKind = .main

    var body: some View {
        DropdownPanel {
            // Should there be too little room even so, as with very large type, the rows scroll.
            FitOrScroll { column }
        }
    }

    /// One view, so that it is the whole column that is asked whether it fits, and not each of its rows.
    private var column: some View {
        VStack(alignment: .leading, spacing: 0) {
            switch page {
            case .more:
                DropdownRow(title: Strings.moreChoices, systemImage: "chevron.left") { page = .main }
                DropdownDivider()
                ForEach(rarer) { row($0) }
            case .personas:
                DropdownRow(title: Strings.persona, systemImage: "chevron.left") { page = .main }
                DropdownDivider()
                PersonaChoiceRows(presenter: presenter)
            case .main:
                ForEach(additions) { row($0) }
                DropdownDivider()
                ForEach(makers) { row($0) }
                // A Mac chooses the persona from the row beneath its composer.
                if presenter.offersPersonas, !MacWindow.isUsed {
                    DropdownRow(title: Strings.persona, systemImage: PersonaSymbol.name, value: presenter.chatPersona?.name ?? "", mark: .opens) {
                        page = .personas
                    }
                }
                DropdownRow(title: Strings.moreChoices, systemImage: "ellipsis", mark: .opens) { page = .more }
            }
        }
    }
}
