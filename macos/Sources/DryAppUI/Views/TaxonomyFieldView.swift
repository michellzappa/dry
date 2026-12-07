import DryCore
import SwiftUI

/// Compact combobox row backed by taxonomy.json with support for custom entries.
public struct TaxonomyFieldView: View {
    public let title: String
    public let options: [TaxonomyOption]
    @Binding public var value: String?
    public let onCommit: () -> Void
    public var isFocused: FocusState<Bool>.Binding

    @State private var draftText: String = ""

    public init(
        title: String,
        options: [TaxonomyOption],
        value: Binding<String?>,
        isFocused: FocusState<Bool>.Binding,
        onCommit: @escaping () -> Void
    ) {
        self.title = title
        self.options = options
        self._value = value
        self.isFocused = isFocused
        self.onCommit = onCommit
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.caption)
                .foregroundStyle(.secondary)

            HStack(spacing: 4) {
                TextField(title, text: $draftText)
                    .textFieldStyle(.roundedBorder)
                    .focused(isFocused)
                    .frame(maxWidth: .infinity)
                    .onSubmit {
                        commitDraft()
                    }
                    .onChange(of: isFocused.wrappedValue) { _, focused in
                        if !focused {
                            commitDraft()
                        }
                    }

                Menu {
                    Button("Clear") {
                        value = nil
                        draftText = ""
                        onCommit()
                    }
                    Divider()
                    ForEach(options) { option in
                        Button(option.label) {
                            value = option.id
                            draftText = option.label
                            onCommit()
                        }
                    }
                } label: {
                    Image(systemName: "chevron.up.chevron.down")
                        .font(.caption)
                        .frame(width: 22, height: 22)
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .frame(width: 24, height: 22)
                .fixedSize()

                if value != nil {
                    Button {
                        value = nil
                        draftText = ""
                        onCommit()
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                    .fixedSize()
                }
            }
        }
        .onAppear {
            syncDraftFromValue()
        }
        .onChange(of: value) { _, _ in
            syncDraftFromValue()
        }
    }

    private func syncDraftFromValue() {
        guard let current = value, !current.isEmpty else {
            draftText = ""
            return
        }
        if let match = options.first(where: { $0.id.caseInsensitiveCompare(current) == .orderedSame }) {
            draftText = match.label
        } else {
            draftText = current
        }
    }

    private func commitDraft() {
        let trimmed = draftText.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            if value != nil {
                value = nil
                onCommit()
            }
            return
        }

        let canonical: String
        if let match = options.first(where: {
            $0.id.caseInsensitiveCompare(trimmed) == .orderedSame ||
                $0.label.caseInsensitiveCompare(trimmed) == .orderedSame
        }) {
            canonical = match.id
            draftText = match.label
        } else {
            canonical = trimmed
        }

        if value != canonical {
            value = canonical
            onCommit()
        }
    }
}
