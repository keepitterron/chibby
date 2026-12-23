// SPDX-License-Identifier: GPL-3.0-or-later

import Foundation

/// Main loop of the page engine: it mounts the root page, hands each press to the page on top,
/// applies the navigation the page asks for, and writes the resulting frame and its mirror.
///
/// It projects to one of two places:
///
/// - **preview**, with no bike: pages render into the mirror only, every press is taken, and
///   nothing is written anywhere;
/// - **a dash**, through a ``ClusterScreen``. While the dash shows its own screens (HU mode,
///   ``ScreenGrant/none``) presses are refused and the mirror says the bike owns the screen; the
///   frame of the page on top is still handed to the screen, which keeps it and writes it as soon
///   as the dash hands the screen over, never before.
///
/// On an assumed grant (the dash stayed silent and the session writes anyway) it behaves as on a
/// confirmed one, except that the mirror says the handover is unconfirmed until the dash confirms.
///
/// Every operation runs in one serial section, in the order it was asked for.
public final class BaseStateManager: @unchecked Sendable {

    /// Where frames go.
    public enum Target: Sendable {
        case stopped
        case preview
        case dash(any ClusterScreen)
    }

    public let stack = NavigationStack<any PageProvider>()

    /// Modal layer sitting above the page stack; restores the page underneath when its queue drains.
    public let popupManager: PopupManager

    private let mirror: ProjectionMirror
    private let rootPageFactory: () -> any PageProvider
    private let interruptSource: any InterruptSource
    private let requestIds = RequestIdGenerator()
    private let serial = AsyncSerialLock()

    private let lock = NSLock()

    // Guarded by `lock`; written only inside the serial section.
    private var target: Target = .stopped
    private var currentGrant: ScreenGrant = .none
    private var pressSequence: UInt64 = 0

    // Touched only inside the serial section.
    private var renderedPage: (any PageProvider)?
    private var mountGeneration: UInt64 = 0
    private var interruptingPage: (any PageProvider)?
    private var interruptTask: Task<Void, Never>?
    private var epoch = 0

    public init(
        rootPageFactory: @escaping () -> any PageProvider,
        mirror: ProjectionMirror,
        clock: any SessionClock,
        interruptSource: any InterruptSource = NoInterruptions(),
        popUpQueue: PopUpQueue = PopUpQueue()
    ) {
        self.rootPageFactory = rootPageFactory
        self.mirror = mirror
        self.interruptSource = interruptSource
        popupManager = PopupManager(
            screen: { nil },
            onRestoreBase: {},
            mirror: mirror,
            clock: clock,
            queue: popUpQueue
        )
        popupManager.screen = { [weak self] in self?.screen }
        popupManager.onRestoreBase = { [weak self] in await self?.projectActivePage() }
        popupManager.runSerially = { [weak self] work in
            Task { [weak self] in
                guard let self else { return }
                await self.serial.withLock { await work() }
            }
        }
    }

    // MARK: State

    /// Whether frames reach the dash, and on whose word. ``ScreenGrant/confirmed`` in preview.
    public var grant: ScreenGrant {
        lock.synchronized { currentGrant }
    }

    /// Whether the engine runs with no dash.
    public var isPreview: Bool {
        lock.synchronized {
            if case .preview = target { return true }
            return false
        }
    }

    /// The dash frames go to, or `nil` in preview or when stopped.
    public var screen: (any ClusterScreen)? {
        lock.synchronized {
            if case .dash(let screen) = target { return screen }
            return nil
        }
    }

    /// Stamps a press. A press is only delivered to a page mounted before it was stamped: one made
    /// while looking at a page that has since been replaced is dropped.
    public func nextPressSequence() -> UInt64 {
        lock.synchronized {
            pressSequence += 1
            return pressSequence
        }
    }

    // MARK: Lifecycle

    /// Starts projecting to `target`, preview or a dash, replacing whatever it projected to before.
    ///
    /// With `resetStack` the stack starts over from a fresh root, as for a new session; without it
    /// the rider stays where they were. The root is mounted at once: on a dash that has not granted
    /// the screen, its frame waits in the screen until the grant.
    public func start(_ target: Target, resetStack: Bool) async {
        await serial.withLock {
            interruptTask?.cancel()
            popupManager.clear()
            renderedPage = nil
            if resetStack {
                stack.clear()
                interruptingPage = nil
            }
            epoch += 1
            let grant: ScreenGrant
            switch target {
            case .stopped: grant = .none
            case .preview: grant = .confirmed
            case .dash(let screen): grant = screen.screenGrant
            }
            lock.synchronized {
                self.target = target
                currentGrant = grant
            }
            if case .stopped = target {
                stack.clear()
                interruptingPage = nil
                mirror.clear()
                return
            }
            startInterruptCollector(epoch: epoch)

            stack.installRoot(rootPageFactory())
            if grant == .none {
                mirror.publishClusterOwnsScreen()
            }
            await projectActivePage()
        }
    }

    /// Stops the engine: nothing is projected, the stack and the modal layer are dropped and the
    /// mirror goes idle.
    public func stop() async {
        await start(.stopped, resetStack: true)
    }

    // MARK: Inputs

    /// Hands a press to the modal layer or the page on top, from the handlebar or a mirror tap
    /// alike. Returns whether it was delivered.
    ///
    /// Refused while the dash owns the screen, when it was made before the page on top was mounted
    /// (see ``nextPressSequence()``), and when `renderToken` is given and is not the render the
    /// mirror shows.
    @discardableResult
    public func press(_ functionId: FunctionId, sequence: UInt64, renderToken: UInt64? = nil) async -> Bool {
        await serial.withLock {
            guard isRunning, grant != .none, sequence > mountGeneration else { return false }
            guard let page = stack.peek(), page === renderedPage else { return false }
            if let renderToken, mirror.state.projection?.renderToken != renderToken { return false }
            if await popupManager.onInput(functionId) { return true }
            await apply(page.onInput(functionId))
            return true
        }
    }

    /// Re-projects the page on top without touching the stack: its data changed.
    public func invalidate() async {
        await serial.withLock { await projectActivePage() }
    }

    /// Reads the grant off the dash and follows it if it moved: a mode change, or a grant assumed
    /// after the dash stayed silent.
    public func refreshGrant() async {
        await serial.withLock { await refreshGrantLocked() }
    }

    /// Catches up on everything time-based: the grant, the expiry of the modal and the status bar.
    public func tick() async {
        await serial.withLock {
            await refreshGrantLocked()
            await popupManager.tick()
            if let screen, grant != .none {
                mirror.publishIndicators(screen.activeIndicators)
            }
        }
    }

    public func postPopUp(_ popUp: QueuedPopUp) async {
        await serial.withLock {
            guard isRunning else { return }
            await popupManager.post(popUp)
        }
    }

    public func dismissPopUp() async {
        await serial.withLock { await popupManager.dismissActive() }
    }

    /// Waits until every operation asked for before this call has run.
    public func settle() async {
        await serial.withLock {}
    }

    // MARK: Internals

    private var isRunning: Bool {
        lock.synchronized {
            if case .stopped = target { return false }
            return true
        }
    }

    private func setGrant(_ grant: ScreenGrant) {
        lock.synchronized { currentGrant = grant }
    }

    private func startInterruptCollector(epoch: Int) {
        let stream = interruptSource.interrupting()
        interruptTask = Task { [weak self] in
            for await claim in stream {
                guard let self else { return }
                await self.onInterruptChanged(claim, epoch: epoch)
            }
        }
    }

    private func refreshGrantLocked() async {
        guard let screen else { return }
        let granted = screen.screenGrant
        guard granted != grant else { return }
        setGrant(granted)
        if granted == .none {
            // The stack is kept, so the same page comes back with the screen.
            renderedPage = nil
            mirror.publishClusterOwnsScreen()
            return
        }
        // A confirmation after an assumed grant needs no wipe here: the session forgets what the
        // dash shows on every 0x09 and repaints it itself.
        if !stack.hasRoot {
            stack.installRoot(rootPageFactory())
        }
        await projectActivePage()
    }

    /// Mounts, redraws or withdraws the page claiming the screen. The claim is honoured whatever
    /// the grant, so the page is already mounted when the dash hands the screen over.
    private func onInterruptChanged(_ page: (any PageProvider)?, epoch: Int) async {
        await serial.withLock {
            guard epoch == self.epoch, isRunning else { return }
            guard let page else {
                await withdrawInterrupt()
                return
            }
            if page === interruptingPage {
                await projectActivePage()
                return
            }
            // A claim replaces the one before it, with every subpage it had pushed.
            stack.clearInterrupt()
            interruptingPage = page
            stack.interrupt(page)
            await projectActivePage()
        }
    }

    private func withdrawInterrupt() async {
        guard interruptingPage != nil else { return }
        interruptingPage = nil
        stack.clearInterrupt()
        // A claim raised before there was a root leaves nothing to fall back to.
        if !stack.hasRoot, grant != .none {
            stack.installRoot(rootPageFactory())
        }
        await projectActivePage()
    }

    /// The one place a ``NavigationAction`` moves the stack.
    private func apply(_ action: NavigationAction) async {
        switch action {
        case .next(let page):
            stack.push(page)
            await projectActivePage()
        case .pop:
            if stack.pop() != nil {
                await projectActivePage()
            }
        case .replace(let page):
            stack.replace(page)
            await projectActivePage()
        case .interrupt(let page):
            stack.interrupt(page)
            await projectActivePage()
        case .reset:
            stack.resetToRoot()
            await projectActivePage()
        case .invalidate:
            await projectActivePage()
        case .none:
            break
        }
    }

    /// Pops the finished pages, renders the one on top and publishes it: the mirror first, the write after, the verdict
    /// last. That order leaves a refused frame painted in the mirror and marked as such, which is
    /// the truth: the dash still shows the previous page.
    private func projectActivePage() async {
        let target = lock.synchronized { self.target }
        while let top = stack.peek(), top.isFinished, stack.pop() != nil {}
        guard let page = stack.peek() else { return }
        switch target {
        case .stopped:
            return

        case .preview:
            mount(page)
            let token = mirror.publishPage(page.mirror(), trail: stack.snapshot().map(\.name))
            mirror.publishDelivery(token, .preview)

        case .dash(let screen):
            let projectingOn = grant
            let frame = page.render(requestId: requestIds.nextId())
            guard projectingOn != .none else {
                // Kept by the screen and written on the grant; the mirror says the bike owns it.
                try? await screen.show(frame)
                return
            }
            mount(page)
            mirror.publishIndicators(screen.activeIndicators)
            let token = mirror.publishPage(page.mirror(), trail: stack.snapshot().map(\.name))
            let result: Result<Void, Error>
            do {
                try await screen.show(frame)
                result = .success(())
            } catch {
                result = .failure(error)
            }
            mirror.publishDelivery(token, .of(result, handoverConfirmed: projectingOn == .confirmed))
        }
    }

    /// A page that was not the one on screen starts a new mount: presses stamped before it are
    /// dropped.
    private func mount(_ page: any PageProvider) {
        guard page !== renderedPage else { return }
        renderedPage = page
        mountGeneration = nextPressSequence()
    }
}
