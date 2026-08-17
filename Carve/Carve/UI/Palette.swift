import SwiftUI
import UIKit

extension Color {
  /// Второстепенный текст: длительность и дистанция в строке списка, пояснения, подписи.
  ///
  /// Системный `.secondary` пришлось заменить: замер по скриншоту светлой темы
  /// (`fixtures/contrast.py`) дал rgb(127,127,127) на белом — это 4,00:1 при пороге 4,5:1
  /// из критериев приёмки. Глазами разница незаметна, измерением — заметна.
  /// Здесь тон темнее ровно настолько, чтобы порог выполнялся в обеих темах.
  static let supportingText = Color(
    uiColor: UIColor { traits in
      traits.userInterfaceStyle == .dark
        ? UIColor(white: 0.68, alpha: 1)
        : UIColor(white: 0.39, alpha: 1)
    }
  )
}
