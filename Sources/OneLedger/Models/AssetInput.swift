import Foundation
import LedgerCore

struct AssetInput {
  var existing: UUID? = nil
  var owner: UUID
  var kind: AssetKind
  var account: String
  var name: String
  var code = ""
  var category = "待分类"
  var amount: String
  var cost = ""
  var gain = ""
  var pending = ""
  var date: String
  var note = ""
  var creditCardAccount: CreditCardAccount? = nil
}
