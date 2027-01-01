import HearthDomain
import SwiftUI

/// The project sheet: its name, its instructions, its reference files and, for one that exists, a way to delete it.
struct ProjectView: View {
    let presenter: ProjectPresenter

    @State private var isFileImporterPresented = false

    var body: some View {
        @Bindable var viewModel = presenter.viewModel
        NavigationStack {
            Form {
                Section(Strings.projectName) {
                    TextField(Strings.projectNamePlaceholder, text: $viewModel.name)
                        .accessibilityLabel(Strings.projectName)
                }
                Section {
                    TextField(Strings.projectInstructionsPlaceholder, text: $viewModel.instructions, axis: .vertical)
                        .lineLimit(3...10)
                        .accessibilityLabel(Strings.projectInstructions)
                } header: {
                    Text(Strings.projectInstructions)
                } footer: {
                    Text(Strings.projectInstructionsFooter)
                }
                filesSection(files: presenter.fileRows, isTooLargeToSync: viewModel.isTooLargeToSync)
                // Only a project that exists can be deleted, so a new one has no such section at all.
                if viewModel.isExisting {
                    Section {
                        Button(Strings.deleteProject, role: .destructive) { viewModel.isConfirmingDelete = true }
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .background(HearthColor.paper)
            .navigationTitle(viewModel.isExisting ? Strings.editProject : Strings.newProject)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(Strings.cancel, action: presenter.cancelAction)
                        .foregroundStyle(HearthColor.mute)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(Strings.done) { Task { await presenter.saveAction() } }
                        .fontWeight(.semibold)
                        .foregroundStyle(viewModel.canSave ? HearthColor.pine : HearthColor.mute)
                        .disabled(!viewModel.canSave)
                }
            }
        }
        .tint(HearthColor.pine)
        // Changes cannot be swiped away; Cancel asks before letting them go.
        .interactiveDismissDisabled(viewModel.hasChanges)
        .discardChangesDialog(isPresented: $viewModel.isConfirmingDiscard, discardAction: presenter.discardChangesAction)
        .confirmationDialog(Strings.deleteProjectQuestion, isPresented: $viewModel.isConfirmingDelete, titleVisibility: .visible) {
            Button(Strings.deleteProject, role: .destructive) {
                Haptics.play(.warning)
                Task { await presenter.deleteAction() }
            }
            Button(Strings.cancel, role: .cancel) {}
        }
        .alert(Strings.projectFilesRefused, isPresented: $viewModel.isShowingRefusedFiles) {
            Button(Strings.ok, role: .cancel) {}
        } message: {
            Text(viewModel.refusedFilesMessage)
        }
        .alert(Strings.projectSaveFailed, isPresented: $viewModel.isShowingSaveFailure) {
            Button(Strings.ok, role: .cancel) {}
        }
        .documentImporter(isPresented: $isFileImporterPresented) { result in
            presenter.addDocumentsAction(result)
        }
    }

    // MARK: Reference files

    /// The files, each of which can be swiped away or removed with its button, and the button that adds more.
    private func filesSection(files: [ProjectFileRowViewConfiguration], isTooLargeToSync: Bool) -> some View {
        Section {
            ForEach(files) { file in
                ProjectFileRow(file: file) { presenter.removeDocumentAction(file.id) }
            }
            // Left out altogether once there are files, not folded away: a row of a form keeps its least height
            // even when what is in it has none, which left a gap a row high under the last file.
            if files.isEmpty {
                Text(Strings.projectNoFiles)
                    .foregroundStyle(HearthColor.mute)
                    .listRowSeparator(.hidden)
            }
            Button(action: { isFileImporterPresented = true }, label: {
                Label(Strings.projectAddFiles, systemImage: "plus")
                    .foregroundStyle(HearthColor.pine)
            })
        } header: {
            Text(files.isEmpty ? Strings.projectFiles : Strings.projectFilesCount(files.count))
        } footer: {
            VStack(alignment: .leading, spacing: HearthSpacing.s6) {
                Text(Strings.projectFilesFooter)
                Text(Strings.projectFilesTooLargeToSync)
                    .folded(!isTooLargeToSync)
            }
        }
    }
}
