import SwiftUI
import StoreKit

@MainActor @Observable
final class ChartPurchase {
    static let shared = ChartPurchase()
    static let productID = "com.bokki.checker.advanced"

    private(set) var unlocked = false
    private(set) var product: Product?
    private(set) var busy = false
    private(set) var notice: String?
    private var updates: Task<Void, Never>?

    func start() async {
        if updates == nil {
            updates = Task { [weak self] in
                for await update in Transaction.updates {
                    guard let self else { return }
                    if case let .verified(transaction) = update, transaction.productID == Self.productID {
                        await self.refresh()
                        await transaction.finish()
                    }
                }
            }
        }
        await refresh()
        await loadProduct()
    }

    nonisolated static func permits(productID: String, verified: Bool, nonConsumable: Bool, revoked: Bool) -> Bool {
        verified && productID == "com.bokki.checker.advanced" && nonConsumable && !revoked
    }

    func refresh() async {
        var entitled = false
        for await result in Transaction.currentEntitlements {
            if case let .verified(transaction) = result,
               Self.permits(productID: transaction.productID, verified: true,
                            nonConsumable: transaction.productType == .nonConsumable,
                            revoked: transaction.revocationDate != nil) {
                entitled = true
            }
        }
        unlocked = entitled
    }

    func loadProduct() async {
        guard product == nil else { return }
        do {
            product = try await Product.products(for: [Self.productID]).first { $0.type == .nonConsumable }
        } catch { notice = error.localizedDescription }
    }

    func buy() async {
        guard !busy, !unlocked else { return }
        busy = true
        notice = nil
        defer { busy = false }
        await loadProduct()
        guard let product else { notice = tr("현재 구매 가격을 불러올 수 없습니다."); return }
        do {
            switch try await product.purchase() {
            case let .success(.verified(transaction)):
                await refresh()
                await transaction.finish()
            case .success(.unverified):
                notice = tr("구매를 확인할 수 없습니다.")
            case .pending:
                notice = tr("구매 승인 대기 중")
            case .userCancelled: break
            @unknown default: notice = tr("구매를 확인할 수 없습니다.")
            }
        } catch { notice = error.localizedDescription }
    }

    func restore() async {
        guard !busy else { return }
        busy = true
        notice = nil
        defer { busy = false }
        do {
            try await AppStore.sync()
            await refresh()
            if !unlocked { notice = tr("복원할 구매가 없습니다.") }
        } catch { notice = error.localizedDescription }
    }
}

struct ChartProBadge: View {
    var owned = false
    var body: some View {
        HStack(spacing: 3) {
            Image(systemName: owned ? "checkmark" : "sparkle")
            Text(verbatim: "PRO").tracking(0.5)
        }.font(.caption2.bold()).foregroundStyle(.black)
            .padding(.horizontal, 7).padding(.vertical, 4)
            .background(Color(red: 0.47, green: 0.94, blue: 0.8), in: Capsule())
            .fixedSize()
    }
}

struct ChartFeatureRow: View {
    let icon: String
    let name: String
    let detail: String
    var premium = false
    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: icon).font(.title3).foregroundStyle(.teal).frame(width: 26)
            VStack(alignment: .leading, spacing: 3) {
                Text(name).font(.body.weight(.semibold)).foregroundStyle(.primary)
                Text(detail).font(.subheadline).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
            if premium && !ChartPurchase.shared.unlocked { ChartProBadge() }
        }.padding(.vertical, 4)
    }
}

struct ChartProPage: View {
    var body: some View {
        List { ChartPurchaseControls() }
            .navigationTitle("BOKKI Chart PRO").navigationBarTitleDisplayMode(.inline)
    }
}

struct ChartPurchaseControls: View {
    @State private var purchase = ChartPurchase.shared

    var body: some View {
        Section {
            VStack(alignment: .leading, spacing: 13) {
                HStack {
                    Text("BOKKI Chart").font(.title.bold())
                    ChartProBadge(owned: purchase.unlocked)
                }
                HStack(spacing: 4) {
                    ForEach([Color.red, .orange, .yellow, .green, .mint, .cyan, .blue, .indigo, .purple, .pink], id: \.self) { color in
                        RoundedRectangle(cornerRadius: 5).fill(color)
                    }
                }.frame(height: 28).accessibilityHidden(true)
                Text(purchase.unlocked ? tr("모든 PRO 기능을 사용할 수 있습니다.") : tr("한 번 구매로 모든 PRO 기능을 사용하세요. 구독료는 없습니다."))
                    .font(.subheadline).fixedSize(horizontal: false, vertical: true)
                if !purchase.unlocked {
                    Button {
                        Task { if purchase.product == nil { await purchase.loadProduct() } else { await purchase.buy() } }
                    } label: {
                        Text(purchase.product.map { tr("PRO 구매") + " · " + $0.displayPrice } ?? tr("구매 가격 다시 불러오기"))
                            .font(.headline).foregroundStyle(.black).frame(maxWidth: .infinity, minHeight: 48)
                            .background(Color(red: 0.47, green: 0.94, blue: 0.8), in: RoundedRectangle(cornerRadius: 14))
                    }.buttonStyle(.plain).disabled(purchase.busy)
                    Button(tr("구매 복원")) { Task { await purchase.restore() } }
                        .buttonStyle(.borderless).foregroundStyle(.white).font(.subheadline)
                        .frame(maxWidth: .infinity).disabled(purchase.busy)
                    if purchase.busy { ProgressView().tint(.white) }
                    if let notice = purchase.notice { Text(notice).font(.footnote) }
                }
            }.foregroundStyle(.white).padding(.vertical, 8)
                .listRowBackground(Color(red: 0.07, green: 0.09, blue: 0.13))
        }.task { await purchase.start() }
        Section(tr("무료")) {
            ChartFeatureRow(icon: "photo", name: tr("기본 PNG"), detail: tr("긴 변 1,280px · 화면 보기와 간편 공유"))
        }
        Section("BOKKI Chart PRO") {
            ChartFeatureRow(icon: "photo.badge.plus", name: tr("사진으로 만들기"), detail: tr("사진의 색을 ONE CHART 또는 클래식 24로 저장"))
            ChartFeatureRow(icon: "photo.on.rectangle", name: tr("고화질 PNG"), detail: tr("긴 변 4,096px · 확대와 고해상도 작업"))
            ChartFeatureRow(icon: "rectangle.on.rectangle", name: CubeMode.pair.title, detail: tr("같은 사진의 보정 전후를 비교해 색 변환 추정"))
            ChartFeatureRow(icon: "cube.transparent", name: CubeMode.file.title, detail: tr("기존 .cube를 ONE CHART 또는 Classic 24로 보기"))
            ChartFeatureRow(icon: "printer", name: tr("인쇄용 PDF"), detail: tr("A4·A3 · 용지 방향과 여백 조절"))
            ChartFeatureRow(icon: "cube", name: tr("LUT 및 색상 수치"), detail: tr("사진 룩은 .cube, 지원 차트의 색상 값은 JSON으로 저장"))
        }
    }
}
