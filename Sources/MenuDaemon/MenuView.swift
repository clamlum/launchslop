import MenuProtocol
import SwiftUI

@MainActor
final class MenuState: ObservableObject {
    @Published var prompt: String = ""
    @Published var placeholder: String = ""
    @Published var query: String = "" {
        didSet {
            if query != oldValue {
                recomputeMatches()
            }
        }
    }
    @Published var filteredItems: [String] = []
    @Published var selectedIndex: Int = 0
    @Published var visibleLines: Int = 10
    @Published var focusTrigger: UUID = UUID()

    private(set) var allItems: [String] = []
    private(set) var tabAccept: Bool = true

    var onSelectItem: ((String) -> Void)?

    func configure(with request: MenuRequest) {
        prompt = request.prompt
        placeholder = request.placeholder
        visibleLines = request.lines
        tabAccept = request.tabAccept
        allItems = request.items
        query = ""
        filteredItems = request.items
        selectedIndex = 0
        focusTrigger = UUID()
    }

    func moveSelection(by delta: Int) {
        let count = filteredItems.count
        guard count > 0 else { return }
        selectedIndex = ((selectedIndex + delta) % count + count) % count
    }

    var currentSelection: String? {
        guard selectedIndex >= 0, selectedIndex < filteredItems.count else { return nil }
        return filteredItems[selectedIndex]
    }

    private func recomputeMatches() {
        filteredItems = FuzzyMatcher.filterAndRank(query: query, items: allItems)
        selectedIndex = 0
    }
}

struct MenuView: View {
    @ObservedObject var state: MenuState
    @FocusState private var isInputFocused: Bool

    static let rowHeight: CGFloat = 28
    static let inputBarHeight: CGFloat = 44
    static let verticalPadding: CGFloat = 12

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                if !state.prompt.isEmpty {
                    Text(state.prompt)
                        .font(.system(size: 14, weight: .semibold, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .fixedSize()
                }

                TextField(state.placeholder, text: $state.query)
                    .textFieldStyle(.plain)
                    .font(.system(size: 14, design: .monospaced))
                    .focused($isInputFocused)
                    .onChange(of: state.focusTrigger) { _ in
                        isInputFocused = true
                    }
                    .onAppear {
                        isInputFocused = true
                    }

                if !state.allItems.isEmpty {
                    Text("\(state.filteredItems.count)/\(state.allItems.count)")
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(.tertiary)
                        .fixedSize()
                }
            }
            .padding(.horizontal, 14)
            .frame(height: Self.inputBarHeight)

            Divider()
                .opacity(0.4)

            if state.filteredItems.isEmpty {
                VStack {
                    Text("No matches")
                        .font(.system(size: 13, design: .monospaced))
                        .foregroundStyle(.tertiary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .padding(.vertical, 6)
            } else {
                ScrollViewReader { proxy in
                    ScrollView(.vertical, showsIndicators: false) {
                        LazyVStack(spacing: 2) {
                            ForEach(Array(state.filteredItems.enumerated()), id: \.offset) { index, item in
                                let isSelected = index == state.selectedIndex
                                HStack {
                                    Text(item)
                                        .font(.system(size: 13, design: .monospaced))
                                        .lineLimit(1)
                                        .truncationMode(.middle)
                                        .foregroundStyle(isSelected ? Color.white : Color.primary)
                                    Spacer(minLength: 0)
                                }
                                .padding(.horizontal, 10)
                                .frame(height: Self.rowHeight)
                                .background(
                                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                                        .fill(isSelected ? Color.accentColor : Color.clear)
                                )
                                .contentShape(Rectangle())
                                .id(index)
                                .onTapGesture {
                                    state.selectedIndex = index
                                    state.onSelectItem?(item)
                                }
                            }
                        }
                        .padding(.horizontal, 6)
                        .padding(.vertical, 6)
                    }
                    .onChange(of: state.selectedIndex) { newIndex in
                        proxy.scrollTo(newIndex, anchor: nil)
                    }
                    .onChange(of: state.query) { _ in
                        if !state.filteredItems.isEmpty {
                            proxy.scrollTo(0, anchor: .top)
                        }
                    }
                }
            }
        }
        .background(.ultraThinMaterial)
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.14), lineWidth: 1)
        )
    }
}
