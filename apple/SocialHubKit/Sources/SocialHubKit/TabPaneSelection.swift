/// The visible tab can borrow another tab's pane in the wide layout. The source tab still
/// owns its route stack, including when a user closes the pane from a different tab.
public struct TabPaneSelection {
    public private(set) var borrowedFrom: AppSection?

    public init() {}

    public func owner(in section: AppSection) -> AppSection {
        borrowedFrom ?? section
    }

    public mutating func switchTab(from section: AppSection, to next: AppSection, keepVisible: Bool,
                                   hasPane: (AppSection) -> Bool) {
        let source = owner(in: section)
        borrowedFrom = keepVisible && source != next && !hasPane(next) && hasPane(source) ? source : nil
    }

    public mutating func useOwnPane() {
        borrowedFrom = nil
    }
}
