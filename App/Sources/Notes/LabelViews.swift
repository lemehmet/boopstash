import BoopstashCore
import SwiftUI

/// A note's labels (Note ▸ Labels…, ⌃⌘L): type to filter, ↑ and ↓ to
/// choose, Return or a click to put a label on or take it off, and
/// "Create label" for a name no label has.
struct LabelsPopover: View {
    @Bindable var model: AppModel
    let noteID: UUID
    @State private var text = ""
    @State private var highlighted: Int?
    @FocusState private var fieldFocused: Bool

    private var picker: LabelPicker { LabelPicker(labels: model.labelCatalog.labels, typed: text) }

    var body: some View {
        let picker = self.picker
        VStack(alignment: .leading, spacing: 0) {
            TextField("Filter or create labels", text: $text)
                .textFieldStyle(.roundedBorder)
                .padding(8)
                .focused($fieldFocused)
                .onSubmit { activate(picker.target(highlighted: highlighted)) }
                .onKeyPress(.downArrow) { highlighted = picker.move(highlighted, by: 1); return .handled }
                .onKeyPress(.upArrow) { highlighted = picker.move(highlighted, by: -1); return .handled }
            Divider()
            if picker.rows.isEmpty {
                Text(model.labelCatalog.labels.isEmpty ? "No labels yet. Type a name to create one." : "No matching labels.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .padding(12)
            } else {
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 0) {
                            ForEach(Array(picker.rows.enumerated()), id: \.element) { index, row in
                                LabelPickerRow(row: row, checked: isChecked(row), highlighted: index == highlighted) { activate(row) }
                                    .id(index)
                                    .onTapGesture { highlighted = index; activate(row) }
                            }
                        }
                        .padding(.vertical, 4)
                    }
                    .frame(maxHeight: 280)
                    .onChange(of: highlighted) { _, index in
                        if let index { proxy.scrollTo(index) }
                    }
                }
            }
        }
        .frame(width: 300)
        .fixedSize(horizontal: false, vertical: true)
        .onAppear {
            fieldFocused = true
            highlighted = picker.initialHighlight(typed: text)
        }
        .onChange(of: text) { _, typed in highlighted = picker.initialHighlight(typed: typed) }
    }

    private func isChecked(_ row: LabelPicker.Row) -> Bool {
        if case .label(let label) = row { return model.carries(label.id, noteID) }
        return false
    }

    private func activate(_ row: LabelPicker.Row?) {
        switch row {
        case .label(let label):
            model.toggleLabel(label.id, on: noteID)
        case .create(let name):
            if model.createLabel(named: name, on: noteID) != nil { text = "" }
        case nil:
            NSSound.beep()
        }
    }
}

/// One row of a label checklist: a label with its tick, or the offer to
/// create one. The popover's and the sheet's for several notes.
struct LabelPickerRow: View {
    let row: LabelPicker.Row
    let checked: Bool
    let highlighted: Bool
    let activate: () -> Void

    var body: some View {
        HStack(spacing: 8) {
            switch row {
            case .label(let label):
                Image(systemName: "checkmark")
                    .opacity(checked ? 1 : 0)
                    .frame(width: 14)
                Circle().fill(Color(labelHex: label.color)).frame(width: 12, height: 12)
                VStack(alignment: .leading, spacing: 1) {
                    Text(label.name).lineLimit(1)
                    if !label.details.isEmpty {
                        Text(label.details).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    }
                }
                Spacer(minLength: 0)
            case .create(let name):
                Image(systemName: "plus").frame(width: 14)
                Text("Create label “\(name)”").lineLimit(1)
                Spacer(minLength: 0)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 4)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(highlighted ? Color.accentColor.opacity(0.18) : .clear, in: RoundedRectangle(cornerRadius: 5))
        .padding(.horizontal, 4)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
        .accessibilityAddTraits(checked ? .isSelected : [])
        .accessibilityAction { activate() }
    }
}

/// Labels… for several selected notes (#336): the popover's checklist
/// (type to filter, ↑ and ↓ to choose, Return or a click to tick), opened
/// with the labels every note carries ticked. Nothing changes until Apply,
/// which puts exactly the ticked labels on every one of the notes.
struct SeveralNotesLabelsSheet: View {
    @Bindable var model: AppModel
    let request: SeveralNotesLabels
    @State private var ticked: Set<UUID> = []
    @State private var text = ""
    @State private var highlighted: Int?
    @FocusState private var fieldFocused: Bool
    @Environment(\.dismiss) private var dismiss

    private var picker: LabelPicker { LabelPicker(labels: model.labelCatalog.labels, typed: text, offersCreate: false) }
    private var count: Int { request.noteIDs.count }

    var body: some View {
        let picker = self.picker
        VStack(alignment: .leading, spacing: 0) {
            Text("Labels for \(count) Notes")
                .font(.headline)
                .accessibilityAddTraits(.isHeader)
                .padding([.horizontal, .top], 12)
            TextField("Filter labels", text: $text)
                .textFieldStyle(.roundedBorder)
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .focused($fieldFocused)
                .onSubmit { toggle(picker.target(highlighted: highlighted)) }
                .onKeyPress(.downArrow) { highlighted = picker.move(highlighted, by: 1); return .handled }
                .onKeyPress(.upArrow) { highlighted = picker.move(highlighted, by: -1); return .handled }
            Divider()
            if picker.rows.isEmpty {
                Text(model.labelCatalog.labels.isEmpty ? "No labels yet. Make some in Settings ▸ Labels, or from one note’s Labels…." : "No matching labels.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .padding(12)
            } else {
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 0) {
                            ForEach(Array(picker.rows.enumerated()), id: \.element) { index, row in
                                LabelPickerRow(row: row, checked: isTicked(row), highlighted: index == highlighted) { toggle(row) }
                                    .id(index)
                                    .onTapGesture { highlighted = index; toggle(row) }
                            }
                        }
                        .padding(.vertical, 4)
                    }
                    .frame(maxHeight: 280)
                    .onChange(of: highlighted) { _, index in
                        if let index { proxy.scrollTo(index) }
                    }
                }
            }
            Divider()
            Text("Apply replaces the labels on \(count) notes with the ticked ones.")
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 12)
                .padding(.top, 10)
            HStack {
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }
                    .keyboardShortcut(.cancelAction)
                // Return ticks the highlighted label, so Apply is ⌘Return.
                Button("Apply") {
                    model.setLabels(ticked, on: request.noteIDs)
                    dismiss()
                }
                .keyboardShortcut(.return, modifiers: .command)
                .help("Replace the labels on \(count) notes (⌘Return)")
            }
            .padding(12)
        }
        .frame(width: 340)
        .fixedSize(horizontal: false, vertical: true)
        .onAppear {
            ticked = request.common
            fieldFocused = true
            highlighted = picker.initialHighlight(typed: text)
        }
        .onChange(of: text) { _, typed in highlighted = picker.initialHighlight(typed: typed) }
    }

    private func isTicked(_ row: LabelPicker.Row) -> Bool {
        if case .label(let label) = row { return ticked.contains(label.id) }
        return false
    }

    private func toggle(_ row: LabelPicker.Row?) {
        guard case .label(let label) = row else {
            NSSound.beep()
            return
        }
        if ticked.contains(label.id) { ticked.remove(label.id) } else { ticked.insert(label.id) }
    }
}

/// The detail pane while several notes are selected (#336): how many, and
/// what can be done with all of them.
struct SelectedNotesPane: View {
    @Bindable var model: AppModel
    let noteIDs: [UUID]

    var body: some View {
        VStack(spacing: 14) {
            Image(systemName: "square.stack")
                .font(.system(size: 40))
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
            Text("\(noteIDs.count) notes selected")
                .font(.title2)
                .accessibilityAddTraits(.isHeader)
            HStack {
                Button("Labels…") { model.showLabels(for: noteIDs) }
                    .help("Labels… (⌃⌘L): one set of labels for the \(noteIDs.count) notes")
                Button("Export \(noteIDs.count) Notes…") { ExportPanel.run(model: model, only: noteIDs) }
                    .help("Export Selected Notes… (⌥⇧⌘E)")
                Button("Delete \(noteIDs.count) Notes", role: .destructive) { model.requestDelete(noteIDs) }
                    .help("Delete the \(noteIDs.count) notes (⌘⌫ in the list); asks first")
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding()
    }
}

extension FocusedValues {
    /// The key window's Labels popover for its open note, for Note ▸
    /// Labels…; nil when no note is open.
    @Entry var labelsPopover: Binding<Bool>?
}

/// Note ▸ Labels… (⌃⌘L), Remove All Labels (⌃⌥⌘L), Previous Note (⌥⌘↑),
/// Next Note (⌥⌘↓) and Delete. No key-binding preset uses any of the four
/// keys, so they reach the menu from the editor too, and as menu keys they
/// work with the list or the filter field holding the keyboard (#337). With
/// several notes selected the label items and Delete are for all of them
/// (#336): Labels… opens their sheet, and Delete asks first.
struct NoteCommands: Commands {
    let model: AppModel?
    @FocusedValue(\.labelsPopover) private var labelsPopover

    private var selected: [UUID] { model?.selectedNotes ?? [] }
    /// The selected notes that carry a label; more than one is asked about.
    private var labelled: [UUID] { model?.notesToUnlabel ?? [] }

    var body: some Commands {
        CommandMenu("Note") {
            Button("Labels…") {
                if selected.count > 1 { model?.showLabels(for: selected) } else { labelsPopover?.wrappedValue = true }
            }
            .keyboardShortcut("l", modifiers: [.control, .command])
            .disabled(selected.count <= 1 && labelsPopover == nil)
            Button(labelled.count > 1 ? "Remove All Labels…" : "Remove All Labels") { model?.requestRemoveAllLabels(from: selected) }
                .keyboardShortcut("l", modifiers: [.control, .option, .command])
                .disabled(labelled.isEmpty)
            Divider()
            // Through the list as shown; at its ends there is nowhere to go.
            Button("Previous Note") { model?.open(.previous) }
                .keyboardShortcut(.upArrow, modifiers: [.option, .command])
                .disabled(model?.neighbor(.previous) == nil)
            Button("Next Note") { model?.open(.next) }
                .keyboardShortcut(.downArrow, modifiers: [.option, .command])
                .disabled(model?.neighbor(.next) == nil)
            Divider()
            // ⌘⌫ is the list's own key (`NoteListDeleteKey`), not this
            // item's: as a menu key it would also fire while a title or the
            // filter is being typed.
            Button(selected.count > 1 ? "Delete \(selected.count) Notes…" : "Delete Note") { model?.requestDelete(selected) }
                .disabled(selected.isEmpty)
        }
    }
}
