import SwiftUI

struct CustomChartEditor: View {
    @Environment(CustomChartStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State var chart: PatchChart

    static func blank() -> PatchChart {
        PatchChart(id: UUID().uuidString, title: tr("커스텀 차트"), rows: 4, columns: 6,
                   patches: (1...24).map { Patch(name: "\($0)", spec: .gray(0.5)) })
    }

    var body: some View {
        NavigationStack {
            Form {
                TextField(tr("차트 이름"), text: $chart.title)
                if chart.layoutRects == nil && !chart.isPhotoLook {
                    Stepper("\(tr("행")) \(chart.rows)", value: $chart.rows, in: 1...30).onChange(of: chart.rows) { resize() }
                    Stepper("\(tr("열")) \(chart.columns)", value: $chart.columns, in: 1...30).onChange(of: chart.columns) { resize() }
                }
                ForEach($chart.patches) { $patch in
                    NavigationLink {
                        Form {
                            TextField(tr("이름"), text: $patch.name)
                            NavigationLink(tr("색상 편집")) { PatchColorEditor(patch: $patch, original: nil, space: .sRGB) }
                        }
                    } label: {
                        HStack {
                            Rectangle().fill(patch.spec.color(in: .sRGB)).frame(width: 32, height: 26)
                            Text(patch.name)
                        }
                    }
                }.onMove { offsets, destination in
                    if !chart.isPhotoLook { chart.patches.move(fromOffsets: offsets, toOffset: destination) }
                }
            }
            .navigationTitle(tr("커스텀 차트"))
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(tr("취소")) { dismiss() } }
                ToolbarItem(placement: .primaryAction) { EditButton() }
                ToolbarItem(placement: .confirmationAction) {
                    Button(tr("사본 저장")) {
                        var copy = chart
                        copy.id = "custom_\(UUID().uuidString)"
                        copy.baseID = nil
                        if !copy.isPhotoLook { copy.source = tr("사용자 편집") }
                        store.save(copy)
                        dismiss()
                    }
                }
            }
        }
    }

    private func resize() {
        let count = chart.rows * chart.columns
        if chart.patches.count > count {
            chart.patches = Array(chart.patches.prefix(count))
        }
        while chart.patches.count < count {
            chart.patches.append(Patch(name: "\(chart.patches.count + 1)", spec: .gray(0.5)))
        }
    }
}
