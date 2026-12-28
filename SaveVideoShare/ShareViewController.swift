import SaveVideoKit
import SwiftUI
import UIKit

@objc(ShareViewController)
final class ShareViewController: UIViewController {
    private let model = ShareExtensionModel()
    private var hostingController: UIHostingController<ShareExtensionView>?

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemGroupedBackground

        let rootView = ShareExtensionView(
            model: model,
            onClose: { [weak self] in
                self?.closeExtension()
            }
        )

        let hosting = UIHostingController(rootView: rootView)
        addChild(hosting)
        hosting.view.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(hosting.view)
        NSLayoutConstraint.activate([
            hosting.view.topAnchor.constraint(equalTo: view.topAnchor),
            hosting.view.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            hosting.view.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            hosting.view.trailingAnchor.constraint(equalTo: view.trailingAnchor)
        ])
        hosting.didMove(toParent: self)
        self.hostingController = hosting

        let items = extensionContext?.inputItems ?? []
        model.start(with: items)
    }

    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        // Only clean up when the extension itself is actually being dismissed (not when presenting the iOS Share sheet).
        if isBeingDismissed || isMovingFromParent {
            model.cleanupTempMedia()
        }
    }

    private func closeExtension() {
        model.cleanupTempMedia()
        extensionContext?.completeRequest(returningItems: nil, completionHandler: nil)
    }
}
