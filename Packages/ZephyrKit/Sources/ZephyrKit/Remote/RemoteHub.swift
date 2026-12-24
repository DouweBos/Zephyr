import Foundation

/// Serves pages to the Edge and runs their actions; a port of Freewheel's hub. The transport (a CoreBluetooth
/// peripheral on the Mac) hands it messages and sends what it returns.
@MainActor
public final class RemoteHub {
  public private(set) var pages: [any RemotePage]
  public private(set) var visible = 0
  public private(set) var isConnected = false
  private var sent: [String: String] = [:]
  private let send: (String) async -> Void

  public init(pages: [any RemotePage], send: @escaping (String) async -> Void) {
    self.pages = pages
    self.send = send
  }

  public func receive(_ text: String) async {
    guard let message = RemoteMessage(text) else { return }
    switch message {
    case .hello:
      isConnected = true
      sent.removeAll()
      await send("L|\(pages.count)")
      for index in pages.indices { await refresh(index) }
    case .visible(let page):
      guard pages.indices.contains(page) else { return }
      visible = page
      await refresh(page)
    case .action(let page, let id):
      guard pages.indices.contains(page) else { return }
      await pages[page].perform(id)
      await refresh(page)
    }
  }

  /// Polled every couple of seconds while connected.
  public func tick() async {
    guard isConnected, !sent.isEmpty else { return }
    await refresh(visible)
  }

  public func disconnected() {
    isConnected = false
    sent.removeAll()
  }

  /// Pushes the page's layout and status, but only the parts that changed.
  public func refresh(_ index: Int) async {
    let page = pages[index]
    let status = await page.status()
    await sendIfChanged("G\(index)", Self.layout(index: index, page: page))
    await sendIfChanged("S\(index)", "S|\(index)|\(RemoteProtocol.clean(RemoteProtocol.fitStatus(status)))")
  }

  public static func layout(index: Int, page: any RemotePage) -> String {
    var fields = ["G", String(index), page.title, String(page.columns)]
    for button in page.buttons() { fields += [button.id, button.label] }
    return fields.map(RemoteProtocol.clean).joined(separator: "|")
  }

  private func sendIfChanged(_ key: String, _ message: String) async {
    guard sent[key] != message else { return }
    sent[key] = message
    await send(message)
  }
}
