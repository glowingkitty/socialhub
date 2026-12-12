// Web counterpart: frontend/src/lib/components/ChatPdfViewer.tsx.
import PDFKit
import SwiftUI

#if os(iOS)
import UIKit
#else
import AppKit
#endif

struct ChatPdfView {
    let document: PDFDocument
    @Binding var page: Int

    @MainActor
    func makeView(coordinator: Coordinator) -> PDFView {
        let view = PDFView()
        view.backgroundColor = .black
        view.displayDirection = .horizontal
        view.displaysPageBreaks = false
        #if os(iOS)
        view.displayMode = .singlePage
        view.usePageViewController(true, withViewOptions: nil)
        let doubleTap = UITapGestureRecognizer(target: coordinator, action: #selector(Coordinator.toggleZoom(_:)))
        doubleTap.numberOfTapsRequired = 2
        view.addGestureRecognizer(doubleTap)
        #else
        // Trackpad scrolling pages through the document. PDFKit also owns magnification and panning.
        view.displayMode = .singlePageContinuous
        let doubleClick = NSClickGestureRecognizer(target: coordinator, action: #selector(Coordinator.toggleZoom(_:)))
        doubleClick.numberOfClicksRequired = 2
        view.addGestureRecognizer(doubleClick)
        #endif
        view.document = document
        view.autoScales = true
        coordinator.view = view
        NotificationCenter.default.addObserver(coordinator, selector: #selector(Coordinator.pageChanged),
                                               name: .PDFViewPageChanged, object: view)
        return view
    }

    @MainActor
    func updateView(_ view: PDFView, coordinator: Coordinator) {
        coordinator.page = $page
        if let target = document.page(at: page), view.currentPage.map({ document.index(for: $0) }) != page {
            view.autoScales = true
            view.go(to: target)
        }
    }

    @MainActor
    final class Coordinator: NSObject {
        weak var view: PDFView?
        var page: Binding<Int>

        init(page: Binding<Int>) { self.page = page }

        @objc func pageChanged() {
            guard let view, let document = view.document, let current = view.currentPage else { return }
            let index = document.index(for: current)
            if index < document.pageCount, page.wrappedValue != index { page.wrappedValue = index }
        }

        #if os(iOS)
        @objc func toggleZoom(_ gesture: UITapGestureRecognizer) {
            if let view { zoom(in: view, at: gesture.location(in: view)) }
        }
        #else
        @objc func toggleZoom(_ gesture: NSClickGestureRecognizer) {
            if let view { zoom(in: view, at: gesture.location(in: view)) }
        }
        #endif

        private func zoom(in view: PDFView, at point: CGPoint) {
            let fitted = view.scaleFactorForSizeToFit
            guard fitted > 0 else { return }
            if view.scaleFactor > fitted * 1.05 {
                view.autoScales = true
                view.scaleFactor = fitted
            } else if let selected = view.page(for: point, nearest: true) {
                let location = view.convert(point, to: selected)
                view.autoScales = false
                view.maxScaleFactor = max(view.maxScaleFactor, fitted * 4)
                view.scaleFactor = fitted * 2
                let visible = view.convert(view.bounds, to: selected)
                view.go(to: CGRect(x: location.x - visible.width / 2, y: location.y - visible.height / 2,
                                   width: visible.width, height: visible.height), on: selected)
            }
        }
    }

    @MainActor func makeCoordinator() -> Coordinator { Coordinator(page: $page) }
}

#if os(iOS)
extension ChatPdfView: UIViewRepresentable {
    func makeUIView(context: Context) -> PDFView { makeView(coordinator: context.coordinator) }
    func updateUIView(_ view: PDFView, context: Context) { updateView(view, coordinator: context.coordinator) }
}
#else
extension ChatPdfView: NSViewRepresentable {
    func makeNSView(context: Context) -> PDFView { makeView(coordinator: context.coordinator) }
    func updateNSView(_ view: PDFView, context: Context) { updateView(view, coordinator: context.coordinator) }
}
#endif
