import AppKit
import FuzzyFinderCore
import SwiftUI

struct FinderListView: View {
    @Bindable var viewModel: SearchViewModel
    let onRename: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            listHeader
            Divider()
            ScrollViewReader { proxy in
                List(viewModel.rows, selection: $viewModel.selectedID) { item in
                    FinderListRow(
                        item: item,
                        showRelativePath: viewModel.isRecursiveSearchActive,
                        fullPathHighlight: viewModel.query.fullPath
                    )
                    .tag(item.id)
                    .draggable(item.url)
                    .onTapGesture(count: 2) {
                        viewModel.select(id: item.id)
                        viewModel.enterSelectedOrOpen()
                    }
                    .onTapGesture(count: 1) {
                        viewModel.select(id: item.id)
                    }
                    .contextMenu {
                        FinderContextMenu(item: item, viewModel: viewModel, onRename: onRename)
                    }
                }
                .listStyle(.inset(alternatesRowBackgrounds: true))
                .onChange(of: viewModel.selectedID) { _, newValue in
                    viewModel.select(id: newValue)
                    if let newValue {
                        proxy.scrollTo(newValue)
                    }
                }
                .onKeyPress(.space) {
                    viewModel.quickLookSelected()
                    return .handled
                }
                .onKeyPress(.return) {
                    viewModel.enterSelectedOrOpen()
                    return .handled
                }
            }
        }
    }

    private var listHeader: some View {
        HStack(spacing: 8) {
            sortHeaderButton("Name", field: .name, alignment: .leading)
                .frame(maxWidth: .infinity, alignment: .leading)

            sortHeaderButton("Date Modified", field: .dateModified, alignment: .leading)
                .frame(width: 148, alignment: .leading)

            sortHeaderButton("Size", field: .size, alignment: .trailing)
                .frame(width: 78, alignment: .trailing)

            sortHeaderButton("Kind", field: .kind, alignment: .leading)
                .frame(width: 132, alignment: .leading)
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 5)
        .background(Color(nsColor: .controlBackgroundColor).opacity(0.85))
    }

    private func sortHeaderButton(_ title: String, field: FinderSortField, alignment: Alignment) -> some View {
        Button {
            viewModel.setSort(field: field)
        } label: {
            HStack(spacing: 4) {
                if alignment == .trailing { Spacer(minLength: 0) }
                Text(title)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(viewModel.sortField == field ? .primary : .secondary)
                if viewModel.sortField == field && !viewModel.isRecursiveSearchActive {
                    Image(systemName: viewModel.sortAscending ? "chevron.up" : "chevron.down")
                        .font(.system(size: 8.5, weight: .semibold))
                        .foregroundStyle(.secondary)
                }
                if alignment == .leading { Spacer(minLength: 0) }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

private struct FinderListRow: View, Equatable {
    let item: FinderRowItem
    let showRelativePath: Bool
    let fullPathHighlight: Bool

    nonisolated static func == (lhs: FinderListRow, rhs: FinderListRow) -> Bool {
        lhs.item == rhs.item &&
        lhs.showRelativePath == rhs.showRelativePath &&
        lhs.fullPathHighlight == rhs.fullPathHighlight
    }

    var body: some View {
        HStack(spacing: 8) {
            HStack(spacing: 8) {
                FileIconView(
                    path: item.fullPath,
                    isDirectory: item.isDirectory,
                    isAppBundle: item.isAppBundle,
                    size: 18
                )
                .opacity(item.isHidden ? 0.55 : 1.0)

                VStack(alignment: .leading, spacing: 1) {
                    HStack(spacing: 4) {
                        HighlightedText(
                            text: item.name,
                            matchedIndices: item.matchedNameIndices,
                            baseColor: item.isHidden ? .secondary : .primary,
                            font: .system(size: 13)
                        )
                        if item.isSymlink {
                            Image(systemName: "arrow.uturn.right")
                                .font(.system(size: 9))
                                .foregroundStyle(.tertiary)
                        }
                    }
                    if showRelativePath {
                        HighlightedText(
                            text: item.parentRelativePath,
                            matchedIndices: fullPathHighlight ? item.matchedPathIndices : [],
                            baseColor: .secondary,
                            font: .system(size: 10.5)
                        )
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            Text(item.formattedDate)
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .frame(width: 148, alignment: .leading)

            Text(item.formattedSize)
                .font(.system(size: 12).monospacedDigit())
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .frame(width: 78, alignment: .trailing)

            Text(item.kindDescription)
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .truncationMode(.tail)
                .frame(width: 132, alignment: .leading)
        }
        .padding(.vertical, 1)
        .contentShape(Rectangle())
    }
}

struct FinderIconGridView: View {
    @Bindable var viewModel: SearchViewModel
    let onRename: () -> Void

    private let columns = [
        GridItem(.adaptive(minimum: 106, maximum: 124), spacing: 14, alignment: .top)
    ]

    var body: some View {
        ScrollView {
            LazyVGrid(columns: columns, spacing: 18) {
                ForEach(viewModel.rows) { item in
                    FinderIconCell(
                        item: item,
                        isSelected: viewModel.selectedID == item.id
                    )
                    .draggable(item.url)
                    .onTapGesture(count: 2) {
                        viewModel.select(id: item.id)
                        viewModel.enterSelectedOrOpen()
                    }
                    .onTapGesture(count: 1) {
                        viewModel.select(id: item.id)
                    }
                    .contextMenu {
                        FinderContextMenu(item: item, viewModel: viewModel, onRename: onRename)
                    }
                }
            }
            .padding(20)
        }
        .background(Color(nsColor: .textBackgroundColor))
        .onKeyPress(.space) {
            viewModel.quickLookSelected()
            return .handled
        }
        .onKeyPress(.return) {
            viewModel.enterSelectedOrOpen()
            return .handled
        }
    }
}

private struct FinderIconCell: View, Equatable {
    let item: FinderRowItem
    let isSelected: Bool

    nonisolated static func == (lhs: FinderIconCell, rhs: FinderIconCell) -> Bool {
        lhs.item == rhs.item && lhs.isSelected == rhs.isSelected
    }

    var body: some View {
        VStack(spacing: 6) {
            FileIconView(
                path: item.fullPath,
                isDirectory: item.isDirectory,
                isAppBundle: item.isAppBundle,
                size: 58
            )
            .opacity(item.isHidden ? 0.55 : 1.0)
            .padding(6)
            .background(
                isSelected ? Color.primary.opacity(0.09) : Color.clear,
                in: RoundedRectangle(cornerRadius: 7)
            )

            Text(item.name)
                .font(.system(size: 11.5, weight: isSelected ? .medium : .regular))
                .foregroundStyle(isSelected ? Color.white : (item.isHidden ? Color.secondary : Color.primary))
                .lineLimit(2)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 6)
                .padding(.vertical, 2)
                .background(
                    isSelected ? Color.accentColor : Color.clear,
                    in: RoundedRectangle(cornerRadius: 4)
                )
        }
        .frame(width: 106, alignment: .top)
        .contentShape(Rectangle())
    }
}

struct FinderColumnView: View {
    @Bindable var viewModel: SearchViewModel
    let onRename: () -> Void

    var body: some View {
        ScrollView(.horizontal, showsIndicators: true) {
            HStack(spacing: 0) {
                ForEach(Array(viewModel.columnPanes.enumerated()), id: \.element.id) { paneIndex, pane in
                    columnList(paneIndex: paneIndex, pane: pane)
                    Divider()
                }

                if let selected = viewModel.selectedItem, !selected.isDirectory || selected.isAppBundle {
                    FinderInspectorView(viewModel: viewModel, onRenameRequested: onRename)
                        .frame(width: 280)
                    Divider()
                }
            }
            .frame(maxHeight: .infinity)
        }
        .background(Color(nsColor: .textBackgroundColor))
    }

    private func columnList(paneIndex: Int, pane: ColumnPane) -> some View {
        ScrollView {
            LazyVStack(spacing: 1) {
                ForEach(pane.items) { item in
                    let isSelected = pane.selectedPath == item.fullPath
                    HStack(spacing: 7) {
                        FileIconView(
                            path: item.fullPath,
                            isDirectory: item.isDirectory,
                            isAppBundle: item.isAppBundle,
                            size: 16
                        )
                        Text(item.name)
                            .font(.system(size: 12.5))
                            .foregroundStyle(isSelected ? Color.white : Color.primary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                        Spacer(minLength: 4)
                        if item.isDirectory && !item.isAppBundle {
                            Image(systemName: "chevron.right")
                                .font(.system(size: 9.5, weight: .semibold))
                                .foregroundStyle(isSelected ? Color.white.opacity(0.85) : Color.secondary)
                        }
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(
                        isSelected ? Color.accentColor : Color.clear,
                        in: RoundedRectangle(cornerRadius: 5)
                    )
                    .padding(.horizontal, 6)
                    .contentShape(Rectangle())
                    .draggable(item.url)
                    .onTapGesture(count: 2) {
                        viewModel.selectInColumn(paneIndex: paneIndex, item: item)
                        if !item.isDirectory || item.isAppBundle {
                            FileOperations.openItem(item.url)
                        } else {
                            viewModel.navigateTo(path: item.fullPath)
                        }
                    }
                    .onTapGesture(count: 1) {
                        viewModel.selectInColumn(paneIndex: paneIndex, item: item)
                    }
                    .contextMenu {
                        FinderContextMenu(item: item, viewModel: viewModel, onRename: onRename)
                    }
                }
            }
            .padding(.vertical, 6)
        }
        .frame(width: 230)
    }
}

struct FinderContextMenu: View {
    let item: FinderRowItem
    let viewModel: SearchViewModel
    let onRename: () -> Void

    var body: some View {
        Button("Open") {
            FileOperations.openItem(item.url)
        }
        if item.isDirectory && !item.isAppBundle {
            Button("Open Folder") {
                viewModel.navigateTo(path: item.fullPath)
            }
        }
        Menu("Open With") {
            let apps = FileOperations.applicationsForOpening(item.url)
            if apps.isEmpty {
                Text("No Applications Available")
            } else {
                ForEach(apps, id: \.self) { appURL in
                    Button(appURL.deletingPathExtension().lastPathComponent) {
                        FileOperations.openItem(item.url, withApplication: appURL)
                    }
                }
            }
        }
        Button("Quick Look \"\(item.name)\"") {
            QuickLookCoordinator.shared.togglePreview(for: [item.url])
        }
        Divider()
        Button("Reveal in Finder") {
            FileOperations.revealInFinder([item.url])
        }
        Button("Open in Terminal") {
            FileOperations.openInTerminal(item.url)
        }
        Divider()
        Button("Copy \"\(item.name)\"") {
            FileOperations.copyFilesToPasteboard([item.url])
            viewModel.showToast("Copied file")
        }
        Button("Copy Pathname") {
            FileOperations.copyPathToPasteboard(item.url)
            viewModel.showToast("Copied path")
        }
        Divider()
        Button("Rename…") {
            viewModel.select(id: item.id)
            onRename()
        }
        Button("Duplicate") {
            viewModel.select(id: item.id)
            viewModel.duplicateSelected()
        }
        Button("Move to Trash", role: .destructive) {
            viewModel.select(id: item.id)
            viewModel.trashSelected()
        }
    }
}

struct FinderInspectorView: View {
    let viewModel: SearchViewModel
    let onRenameRequested: () -> Void

    var body: some View {
        if let item = viewModel.selectedItem {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    previewSection(for: item)

                    VStack(alignment: .leading, spacing: 3) {
                        Text(item.name)
                            .font(.system(size: 14.5, weight: .semibold))
                            .textSelection(.enabled)
                        Text("\(item.kindDescription) – \(item.formattedSize)")
                            .font(.system(size: 11.5))
                            .foregroundStyle(.secondary)
                    }

                    actionButtons(for: item)

                    Divider()

                    if let meta = viewModel.selectedMetadata {
                        metadataSection(meta)
                    }
                }
                .padding(14)
            }
            .background(Color(nsColor: .windowBackgroundColor))
        } else {
            ContentUnavailableView(
                "No Selection",
                systemImage: "doc.viewfinder",
                description: Text("Select an item to preview and inspect details.")
            )
        }
    }

    @ViewBuilder
    private func previewSection(for item: FinderRowItem) -> some View {
        Group {
            if let preview = viewModel.selectedPreview {
                if preview.isCloudPlaceholder {
                    VStack(spacing: 6) {
                        Image(systemName: "icloud.and.arrow.down")
                            .font(.system(size: 30))
                            .foregroundStyle(.secondary)
                        Text("Stored in iCloud")
                            .font(.system(size: 12, weight: .medium))
                        Text("Not downloaded locally")
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, minHeight: 150)
                } else if let text = preview.textSnippet {
                    ScrollView {
                        Text(text)
                            .font(.system(size: 10.5, design: .monospaced))
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .textSelection(.enabled)
                            .padding(8)
                    }
                    .frame(maxWidth: .infinity, minHeight: 150, maxHeight: 220)
                } else if let thumb = preview.thumbnail {
                    Image(decorative: thumb, scale: 2.0)
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                        .frame(maxWidth: .infinity, minHeight: 150, maxHeight: 200)
                        .padding(8)
                } else {
                    FileIconView(
                        path: item.fullPath,
                        isDirectory: item.isDirectory,
                        isAppBundle: item.isAppBundle,
                        size: 76
                    )
                    .frame(maxWidth: .infinity, minHeight: 130)
                }
            } else {
                FileIconView(
                    path: item.fullPath,
                    isDirectory: item.isDirectory,
                    isAppBundle: item.isAppBundle,
                    size: 76
                )
                .frame(maxWidth: .infinity, minHeight: 130)
            }
        }
        .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 8))
        .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.primary.opacity(0.08), lineWidth: 1))
    }

    private func actionButtons(for item: FinderRowItem) -> some View {
        HStack(spacing: 6) {
            Button("Open") { viewModel.enterSelectedOrOpen() }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)

            Button { viewModel.quickLookSelected() } label: {
                Image(systemName: "eye")
            }
            .help("Quick Look (Space)")
            .controlSize(.small)

            Button { viewModel.openSelectedInTerminal() } label: {
                Image(systemName: "terminal")
            }
            .help("Open in Terminal")
            .controlSize(.small)

            ShareButton(urls: [item.url])
                .frame(width: 24, height: 22)

            Spacer()

            Menu {
                Button("Rename…", action: onRenameRequested)
                Button("Duplicate") { viewModel.duplicateSelected() }
                Button("Copy Pathname") { viewModel.copySelectedPath() }
                Button("Copy File") { viewModel.copySelectedFile() }
                Button("Reveal in Finder") { viewModel.revealSelectedInFinder() }
                Divider()
                Button("Move to Trash", role: .destructive) { viewModel.trashSelected() }
            } label: {
                Image(systemName: "ellipsis.circle")
            }
            .menuStyle(.borderlessButton)
            .frame(width: 24)
        }
    }

    private func metadataSection(_ meta: FileMetadata) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Information")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.secondary)
            metaRow("Kind", meta.contentTypeDescription)
            metaRow("Size", meta.formattedSize)
            if let modified = meta.modifiedDate {
                metaRow("Modified", modified.formatted(date: .abbreviated, time: .shortened))
            }
            if let created = meta.createdDate {
                metaRow("Created", created.formatted(date: .abbreviated, time: .shortened))
            }
            metaRow("Permissions", meta.posixPermissions)
            if let target = meta.symlinkDestination {
                metaRow("Symlink", target)
            }
            metaRow("Where", meta.url.deletingLastPathComponent().path)
        }
    }

    private func metaRow(_ label: String, _ value: String) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Text(label)
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
                .frame(width: 72, alignment: .trailing)
            Text(value)
                .font(.system(size: 11))
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}
