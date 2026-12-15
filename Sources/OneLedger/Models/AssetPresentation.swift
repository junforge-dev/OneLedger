import LedgerCore
import Foundation

enum AssetPresentation: Identifiable {
  case editor(AssetKind, Asset?)
  case detail(Asset)
  var id: String {
    switch self {
    case .editor(let kind, let asset): return "editor|\(kind.rawValue)|\(asset?.id.uuidString ?? "new")"
    case .detail(let asset): return "detail|\(asset.id)"
    }
  }
}
