import SwiftUI

struct SettingsView: View {
    @EnvironmentObject var model: ClipperModel

    var body: some View {
        Form {
            Picker("Store", selection: $model.store) {
                ForEach(Store.all) { Text("\($0.name) · \($0.domain)").tag($0) }
            }
            Stepper(value: $model.target, in: 50...250, step: 1) {
                LabeledContent("Stop at", value: "\(model.target) coupons")
            }
            Text("Kroger allows about \(CouponEngine.cardCap) coupons on a card. Stopping a little short leaves room for coupons you clip yourself in the store app.")
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .formStyle(.grouped)
        .frame(width: 420)
        .fixedSize()
    }
}
